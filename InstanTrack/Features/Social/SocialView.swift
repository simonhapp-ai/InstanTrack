import SwiftUI
import InstanTrackKit

/// Right tab: chats with friends and the flames you build together.
struct SocialView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [UUID] = []
    @State private var showRules = false
    @State private var showSignIn = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.account == nil { AccountCard { showSignIn = true } }
                    FlameRulesCard(expanded: $showRules)
                    if model.friends.isEmpty {
                        emptyState
                    } else {
                        Card(padding: 8) {
                            ForEach(Array(sortedFriends.enumerated()), id: \.element.id) { index, friend in
                                NavigationLink(value: friend.id) { FriendRow(friend: friend) }.buttonStyle(.plain)
                                if index < sortedFriends.count - 1 { Rectangle().fill(Theme.border).frame(height: 1.5).padding(.horizontal, 8) }
                            }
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
                if let friend = model.friends.first(where: { $0.id == id }) { ChatView(friend: friend) }
            }
            .onAppear {
                if UIPreview.name == "chat", path.isEmpty, let first = model.friends.first { path = [first.id] }
            }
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

    private var sortedFriends: [Friend] {
        model.friends.sorted { lhs, rhs in
            let l = model.messages(with: lhs.id).last?.date ?? .distantPast
            let r = model.messages(with: rhs.id).last?.date ?? .distantPast
            return l > r
        }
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
        let last = model.messages(with: friend.id).last
        let unopened = model.unopenedCount(with: friend.id)
        HStack(spacing: 12) {
            Avatar(friend: friend, size: 50)
            VStack(alignment: .leading, spacing: 4) {
                Text(friend.name).font(.headline)
                if unopened > 0 {
                    Label(unopened == 1 ? "1 neue Nachricht" : "\(unopened) neue Nachrichten", systemImage: "square.fill")
                        .font(.subheadline.weight(.heavy)).foregroundStyle(Theme.teal).lineLimit(1)
                } else {
                    Text(preview(last)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 10) {
                    SlotDots(sent: flame.todayMine.sentSlots, color: Theme.accent)
                    SlotDots(sent: flame.todayFriend.sentSlots, color: Theme.teal)
                }
            }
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

    private func preview(_ message: ChatMessage?) -> String {
        guard let message else { return "Schick deinen nächsten Check-in 📸" }
        let prefix = message.fromMe ? "Du: " : ""
        switch message.kind {
        case .text(let text): return prefix + text
        case .checkIn(let snapshot): return prefix + "\(snapshot.slot.title)s-Check-in \(snapshot.emojis)"
        case .goalReached: return prefix + "Tagesziel geschafft ✅"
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
                    rule("sunrise.fill", "Schickt euch jeden Tag alle drei Check-ins: Morgen, Mittag, Abend.")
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
