import SwiftUI
import InstanTrackKit

/// Right tab: chats with friends and the flames you build together.
struct SocialView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [UUID] = []
    @State private var showRules = false
    @State private var showSignIn = false
    @State private var showNewGroup = UIPreview.name == "group-new"

    var body: some View {
        let chats = model.chats
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.account == nil { AccountCard { showSignIn = true } }
                    FlameRulesCard(expanded: $showRules)
                    if chats.isEmpty {
                        emptyState
                    } else {
                        Card(padding: 8) {
                            ForEach(Array(chats.enumerated()), id: \.element.id) { index, partner in
                                NavigationLink(value: partner.id) {
                                    switch partner {
                                    case .friend(let friend): FriendRow(friend: friend)
                                    case .group(let group): GroupRow(group: group)
                                    }
                                }
                                .buttonStyle(.plain)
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
                KeyToolbarItem(placement: .topBarTrailing) { ProfileKey() }
            }
            .navigationDestination(for: UUID.self) { id in
                if let partner = model.partner(id) { ChatView(partner: partner) }
            }
            .onAppear {
                guard path.isEmpty else { return }
                switch UIPreview.name {
                case "chat": path = model.friends.prefix(1).map(\.id)
                case "group", "group-info", "chat-react": path = model.groups.prefix(1).map(\.id)
                default: break
                }
            }
            .sheet(isPresented: $showNewGroup) { NewGroupSheet { path = [$0] } }
            .sheet(isPresented: $showSignIn) { SignInSheet() }
            .alert("Datenschutz aktualisiert", isPresented: Binding(get: { model.needsPrivacyConsent && UIPreview.name == nil },
                                                                     set: { _ in })) {
                Button("Zustimmen") { model.acceptPrivacyPolicy() }
                Button("Abmelden", role: .cancel) { Task { await model.signOut() } }
            } message: {
                Text("Für Freunde und Chat gilt jetzt die Datenschutzerklärung \(PrivacyPolicy.version) vom \(PrivacyPolicy.date). Du findest sie im Profil unter Rechtliches.")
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

    private func addFriend() {
        if model.account == nil { showSignIn = true } else { model.pendingFriendCode = "" }
    }

    private var emptyState: some View {
        Card {
            EmptyHint(symbol: "flame.fill", title: "Zusammen macht's mehr Spaß",
                      message: "Schickt euch morgens, mittags und abends euren Check-in. Wer beide Ziele schafft, lässt die Flamme wachsen.")
            Button(action: addFriend) {
                Label("Freund hinzufügen", systemImage: "person.badge.plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.primary)
            Button("Demo-Chats ansehen") { model.addDemoFriends() }.buttonStyle(.secondary).frame(maxWidth: .infinity)
        }
    }
}

struct FriendRow: View {
    @Environment(AppModel.self) private var model
    let friend: Friend

    var body: some View {
        let flame = model.flame(for: friend)
        let unopened = model.unopenedCount(with: friend.id)
        HStack(spacing: 12) {
            Avatar(friend: friend, size: 50)
            VStack(alignment: .leading, spacing: 4) {
                Text(friend.name).font(.headline)
                ChatPreviewLine(partnerID: friend.id, unopened: unopened)
                HStack(spacing: 10) {
                    SlotDots(sent: flame.todayMine.sentSlots, color: Theme.accent)
                    SlotDots(sent: flame.todayFriend.sentSlots, color: Theme.teal)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 6) {
                FlameBadge(count: flame.count, atRisk: flame.atRisk)
                if flame.freezesLeftMe > 0 {
                    Label("\(flame.freezesLeftMe)", systemImage: "snowflake").font(.caption.weight(.heavy)).foregroundStyle(Theme.freeze)
                        .accessibilityLabel("\(flame.freezesLeftMe) Freeze diese Woche")
                }
            }
        }
        .padding(10)
        .contentShape(Rectangle())
    }
}

/// Second line of a chat in the list: what is new, or the last message with its reactions.
struct ChatPreviewLine: View {
    @Environment(AppModel.self) private var model
    let partnerID: UUID
    let unopened: Int

    var body: some View {
        if unopened > 0 {
            Label(unopened == 1 ? "1 Neuigkeit" : "\(unopened) Neuigkeiten", systemImage: "square.fill")
                .font(.subheadline.weight(.heavy)).foregroundStyle(Theme.teal).lineLimit(1)
        } else {
            Text(text).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var text: String {
        guard let message = model.messages(with: partnerID).last else { return "Schick deinen nächsten Check-in 📸" }
        let prefix = message.fromMe ? "Du: " : message.senderID == nil ? "" : "\(model.sender(of: message)?.firstName ?? ""): "
        let reactions = message.reactions.isEmpty ? "" : "  " + message.reactions.map(\.emoji).joined()
        switch message.kind {
        case .text(let text): return prefix + text + reactions
        case .checkIn(let snapshot): return prefix + "\(snapshot.slot.title)s-Check-in \(snapshot.emojis)" + reactions
        case .goalReached: return prefix + "Tagesziel geschafft ✅" + reactions
        case .reacted(let emoji, _): return prefix + "\(emoji) auf deine Nachricht"
        }
    }
}

/// Signed out: friends and chat need the Instan account (the same as in InstanTrain).
struct AccountCard: View {
    var action: () -> Void

    var body: some View {
        Card {
            HStack(spacing: 12) {
                IconTile(symbol: "person.crop.circle.badge.checkmark", tint: Theme.teal, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Echte Freunde, echte Flammen").font(.headline)
                    Text("Mit deinem Instan-Konto – dasselbe wie in InstanTrain.").font(.subheadline).foregroundStyle(.secondary)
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
                    rule("sunrise.fill", "Schickt euch jeden Tag alle drei Check-ins: Morgen, Mittag, Abend. Eine gemeinsame Gruppe zählt auch.")
                    rule("target", "Ihr erreicht beide euer Tagesziel (Kalorien im Rahmen, genug Eiweiß).")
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
