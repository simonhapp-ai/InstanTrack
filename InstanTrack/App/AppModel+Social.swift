import Foundation
import UIKit
import InstanTrackKit

/// Account, friends and the Snapchat-like chat. Local first: a message is in the chat at once and goes to
/// the server through the outbox. The server only queues messages until the friend's app fetched them.
extension AppModel {
    var account: Account? { data.account }
    var canUseAccounts: Bool { backend != nil }
    /// Signed in, but the privacy policy changed since the consent.
    var needsPrivacyConsent: Bool { data.account != nil && data.privacyAccepted != PrivacyPolicy.version }
    func acceptPrivacyPolicy() { mutate { $0.privacyAccepted = PrivacyPolicy.version } }

    // MARK: Chat (local)

    /// Adds my message to the chat, records the flame slot and queues it for the server (real friends and groups only).
    /// A check-in to a group also counts for the flames with friends in it – they got it, after all.
    func post(_ message: ChatMessage) {
        let friend = data.friends.first { $0.id == message.friendID }
        let group = group(message.friendID)
        let isReal = friend?.isDemo == false || group?.isDemo == false
        mutate { data in
            data.messages.append(message)
            if case .checkIn(let snapshot) = message.kind {
                let friendIDs = Set(data.friends.map(\.id))
                let reached = [message.friendID] + (group?.members.map(\.id).filter(friendIDs.contains) ?? [])
                let day = LocalDay(message.date, calendar: calendar).description
                for id in reached { data.sentSlots[id, default: [:]][day, default: []].insert(snapshot.slot) }
            }
            if let me = data.account?.userID, isReal, let wire = WireMessage(outgoing: message, from: me, toGroup: group != nil) {
                data.outbox.append(OutboxItem(message: wire, photoFile: message.photoFile))
            }
        }
        if !data.outbox.isEmpty { Task { await flushOutbox() } }
    }

    func unopenedCount(with friendID: UUID) -> Int {
        data.messages.filter { $0.friendID == friendID && $0.isUnopened }.count
    }

    /// Tap on a new message: it is shown now and vanishes when the chat is closed (unless saved).
    func open(_ messageID: UUID) {
        mutate { data in
            if let index = data.messages.firstIndex(where: { $0.id == messageID }), data.messages[index].openedAt == nil {
                data.messages[index].openedAt = now()
            }
        }
    }

    func toggleSaved(_ messageID: UUID) {
        mutate { data in
            guard let index = data.messages.firstIndex(where: { $0.id == messageID }) else { return }
            data.messages[index].saved.toggle()
            if data.messages[index].openedAt == nil { data.messages[index].openedAt = now() }
        }
    }

    /// My reaction to a received message: the same emoji again takes it back.
    func react(to messageID: UUID, with emoji: String) {
        guard let index = data.messages.firstIndex(where: { $0.id == messageID }), !data.messages[index].fromMe else { return }
        let message = data.messages[index]
        let next = message.myReaction == emoji ? nil : emoji
        let friend = data.friends.first { $0.id == message.friendID }
        let group = group(message.friendID)
        mutate { data in
            data.messages[index].react(personID: nil, emoji: next)
            guard let me = data.account?.userID, friend?.isDemo == false || group?.isDemo == false else { return }
            // Only the last choice matters when several wait.
            data.outbox.removeAll { $0.message.kind == "reaction" && $0.message.body.target == messageID }
            data.outbox.append(OutboxItem(message: WireMessage(reaction: next, to: message, from: me, inGroup: group != nil, date: now())))
        }
        if !data.outbox.isEmpty { Task { await flushOutbox() } }
    }

    /// My own messages (and the lines about reactions) count as seen once the chat showed them.
    func markSentSeen(with friendID: UUID) {
        func isNew(_ message: ChatMessage) -> Bool {
            message.friendID == friendID && (message.fromMe || message.isNotice) && message.openedAt == nil
        }
        guard data.messages.contains(where: isNew) else { return }
        let date = now()
        mutate { data in
            for index in data.messages.indices where isNew(data.messages[index]) {
                data.messages[index].openedAt = date
            }
        }
    }

    /// Leaving a chat: everything seen and not saved is gone – also its received photos.
    func closeChat(with friendID: UUID) { purge(friendID: friendID) }

    /// At launch no chat is open.
    func closeAllChats() { purge(friendID: nil) }

    private func purge(friendID: UUID?) {
        let after = ChatRetention.afterClosing(data.messages, friendID: friendID)
        guard after.count != data.messages.count else { return }
        let orphans = ChatRetention.orphanedPhotos(before: data.messages, after: after)
        mutate { $0.messages = after }
        for file in orphans { PhotoStore.remove(file) }
    }

    // MARK: Account

    /// Checks at launch that the stored account still has a session (signed out elsewhere → local sign-out).
    func restoreAccount() async {
        guard let backend, data.account != nil else { return }
        if await backend.restoreSession() == nil { signOutLocally() }
    }

    func signInWithApple(idToken: String, nonce: String, fullName: String?) async throws {
        guard let backend else { throw BackendError.notSignedIn }
        let user = try await backend.signInWithApple(idToken: idToken, nonce: nonce, fullName: fullName)
        try await didSignIn(id: user.id, email: user.email, name: user.name)
    }

    func signInWithGoogle() async throws {
        guard let backend else { throw BackendError.notSignedIn }
        let user = try await backend.signInWithGoogle()
        try await didSignIn(id: user.id, email: user.email, name: user.name)
    }

    func signIn(email: String, password: String) async throws {
        guard let backend else { throw BackendError.notSignedIn }
        let user = try await backend.signIn(email: email, password: password)
        try await didSignIn(id: user.id, email: user.email, name: nil)
    }

    /// false = confirm the e-mail first (the link opens the app again).
    func signUp(email: String, password: String) async throws -> Bool {
        guard let backend else { throw BackendError.notSignedIn }
        guard let user = try await backend.signUp(email: email, password: password) else { return false }
        try await didSignIn(id: user.id, email: user.email, name: nil)
        return true
    }

    private func didSignIn(id: UUID, email: String?, name: String?) async throws {
        guard let backend else { return }
        let fallback = name ?? email?.split(separator: "@").first.map { String($0).capitalized } ?? "Ich"
        let profile = try await backend.ensureProfile(userID: id, name: fallback)
        mutate {
            $0.account = Account(userID: id, email: email, displayName: profile.name, friendCode: profile.code)
            $0.privacyAccepted = PrivacyPolicy.version
        }
        toast = "Angemeldet als \(profile.name)"
        await syncSocial()
    }

    func rename(to name: String) async {
        guard let backend, var account = data.account else { return }
        let clean = SupabaseSocialBackend.clean(name)
        guard clean != account.displayName else { return }
        account.displayName = clean
        mutate { $0.account = account }
        try? await backend.rename(userID: account.userID, to: clean)
    }

    func signOut() async {
        await backend?.signOut()
        signOutLocally()
    }

    func deleteAccount() async throws {
        guard let backend else { return }
        try await backend.deleteAccount()
        signOutLocally()
    }

    /// Real friends and their chats leave this phone with the account (demo friends and the diary stay).
    private func signOutLocally() {
        mutate { data in
            let real = Set(data.friends.filter { !$0.isDemo }.map(\.id))
            data.friends.removeAll { real.contains($0.id) }
            data.messages.removeAll { real.contains($0.friendID) }
            for id in real {
                data.friendDays[id] = nil
                data.sentSlots[id] = nil
            }
            data.removeGroups(Set(data.groups.filter { !$0.isDemo }.map(\.id)))
            data.account = nil
            data.photoAIConsent = nil
            data.outbox = []
            data.receivedIDs = []
        }
    }

    // MARK: Friends

    /// Opens `instantrack://freund/CODE` (invite link) or the e-mail confirmation link.
    func handle(url: URL) {
        guard url.scheme == "instantrack" else { return }
        if url.host == "freund", let code = url.pathComponents.dropFirst().first {
            tab = .social
            pendingFriendCode = code
            return
        }
        Task {
            guard let backend, let user = await backend.handle(url: url) else { return }
            try? await didSignIn(id: user.id, email: user.email, name: nil)
        }
    }

    func inviteLink(code: String) -> URL { URL(string: "instantrack://freund/\(code)")! }

    @discardableResult
    func addFriend(code: String) async throws -> Friend {
        guard let backend, data.account != nil else { throw BackendError.notSignedIn }
        let remote = try await backend.addFriend(code: code)
        removeDemoFriends()
        let friend = merge(remote)
        toast = "\(friend.name) ist jetzt dein:e Freund:in"
        await syncSocial()
        return friend
    }

    func removeFriend(_ id: UUID) async {
        if let backend, let me = data.account?.userID, data.friends.first(where: { $0.id == id })?.isDemo == false {
            try? await backend.removeFriend(id, me: me)
        }
        forget(id)
    }

    /// Blocks a friend: friendship ends on both phones, their code no longer works, their chat is gone here.
    func block(_ id: UUID) async {
        if let backend, data.account != nil { try? await backend.block(id) }
        forget(id)
        hideMessages(of: id)
    }

    private func forget(_ id: UUID) {
        let photos = data.messages.filter { $0.friendID == id && !$0.fromMe }.compactMap(\.photoFile)
        mutate { data in
            data.friends.removeAll { $0.id == id }
            data.messages.removeAll { $0.friendID == id }
            data.friendDays[id] = nil
            data.sentSlots[id] = nil
            data.outbox.removeAll { $0.message.recipientID == id }
        }
        for file in photos { PhotoStore.remove(file) }
    }

    /// "Melden": a prepared e-mail to the provider (the user sends it themselves). Contains no message content.
    func reportURL(for friend: Friend, in group: ChatGroup? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = Impressum.email
        components.queryItems = [
            URLQueryItem(name: "subject", value: "InstanTrack: Meldung"),
            URLQueryItem(name: "body", value: "Ich möchte eine Person melden.\n\nName in der App: \(friend.name)\nNutzer-ID: \(friend.id.uuidString)\(group.map { "\nGruppen-ID: \($0.id.uuidString)" } ?? "")\n\nWas ist passiert?\n"),
        ]
        return components.url
    }

    @discardableResult
    private func merge(_ remote: RemoteFriend) -> Friend {
        if let index = data.friends.firstIndex(where: { $0.id == remote.id }) {
            if data.friends[index].name != remote.displayName { mutate { $0.friends[index].name = remote.displayName } }
            return data.friends[index]
        }
        let friend = Friend(id: remote.id, name: remote.displayName, colorIndex: Self.colorIndex(for: remote.id),
                            since: LocalDay(remote.since, calendar: calendar))
        mutate { $0.friends.append(friend) }
        return friend
    }

    /// Stable avatar colour from the id (same on every launch).
    static func colorIndex(for id: UUID) -> Int {
        withUnsafeBytes(of: id.uuid) { $0.reduce(0) { $0 &+ Int($1) } } % 6
    }

    // MARK: Sync

    /// Sends the outbox, updates friends, fetches waiting messages (then deletes them on the server) and
    /// cleans up my messages nobody fetched in 7 days. Safe to call often; failures wait for the next call.
    func syncSocial() async {
        guard let backend, let me = data.account?.userID, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        await flushOutbox()
        if let remote = try? await backend.friends() {
            let ids = Set(remote.map(\.id))
            for friend in remote { merge(friend) }
            let gone = data.friends.filter { !$0.isDemo && !ids.contains($0.id) }.map(\.id)
            if !gone.isEmpty {
                mutate { data in
                    data.friends.removeAll { gone.contains($0.id) }
                    data.messages.removeAll { gone.contains($0.friendID) && !$0.saved }
                    data.outbox.removeAll { gone.contains($0.message.recipientID) }
                }
            }
        }
        // nil = offline or the server does not know groups yet: keep what is here.
        let groupsBefore = Set(data.groups.map(\.id))
        let remoteGroups = try? await backend.groups()
        if let remoteGroups { mergeGroups(remoteGroups, me: me, before: groupsBefore) }
        if let inbox = try? await backend.inbox(me: me) {
            for wire in inbox {
                // The group is not here yet – the message waits on the server.
                if let id = wire.groupID, remoteGroups == nil, group(id) == nil { continue }
                await receive(wire, me: me, backend: backend)
            }
        }
        try? await backend.cleanUpExpired(me: me)
    }

    private func receive(_ wire: WireMessage, me: UUID, backend: SocialBackend) async {
        guard !data.receivedIDs.contains(wire.sharedID), !data.messages.contains(where: { $0.id == wire.sharedID }) else {
            try? await backend.acknowledge(wire)
            return
        }
        let isKnown = wire.groupID.map { group($0) != nil } ?? data.friends.contains { $0.id == wire.senderID }
        if wire.kind == "reaction" {
            if isKnown { receiveReaction(wire, me: me) }
            try? await backend.acknowledge(wire)
            return
        }
        var photoFile: String?
        if let path = wire.photoPath {
            // No photo yet (download failed) → try again next time, the message waits on the server.
            guard let bytes = try? await backend.downloadPhoto(path: path), let image = UIImage(data: bytes) else { return }
            photoFile = PhotoStore.save(image)
        }
        if let message = wire.incoming(photoFile: photoFile), isKnown {
            mutate { data in
                data.messages.append(message)
                if data.friends.contains(where: { $0.id == wire.senderID }) {
                    FlameLog.record(message, in: &data.friendDays[wire.senderID, default: [:]], calendar: calendar)
                }
                if let group = wire.groupID {
                    FlameLog.record(message, in: &data.groupDays[group, default: [:]][wire.senderID, default: [:]], calendar: calendar)
                }
                data.receivedIDs = Array((data.receivedIDs + [message.id]).suffix(500))
            }
        } else if let photoFile {
            PhotoStore.remove(photoFile)
        }
        try? await backend.acknowledge(wire)
    }

    /// Attaches a reaction to its message. If my message is already gone here, a short line tells me about it.
    private func receiveReaction(_ wire: WireMessage, me: UUID) {
        guard let reaction = wire.reaction else { return }
        mutate { data in
            if let index = data.messages.firstIndex(where: { $0.id == reaction.target && $0.friendID == wire.chatID }) {
                data.messages[index].react(personID: wire.senderID, emoji: reaction.emoji)
            } else if reaction.author == me, let emoji = reaction.emoji {
                data.messages.append(ChatMessage(id: wire.sharedID, friendID: wire.chatID, senderID: wire.groupID == nil ? nil : wire.senderID,
                                                 fromMe: false, date: wire.sentAt, kind: .reacted(emoji: emoji, slot: reaction.slot)))
            }
            data.receivedIDs = Array((data.receivedIDs + [wire.sharedID]).suffix(500))
        }
    }

    func flushOutbox() async {
        guard let backend, !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        while let item = data.outbox.first {
            let photo = item.photoFile.flatMap(PhotoStore.chatJPEG)
            var message = item.message
            if photo == nil { message.photoPath = nil }
            do {
                try await backend.send(message, photo: photo)
            } catch BackendError.rejected {
                // Not friends any more or no longer in the group: this one never arrives, the others still do.
            } catch {
                return
            }
            mutate { $0.outbox.removeAll { $0.message.id == item.message.id } }
        }
    }
}
