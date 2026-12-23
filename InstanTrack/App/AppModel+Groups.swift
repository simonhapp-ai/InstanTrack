import Foundation
import InstanTrackKit

/// Someone to chat with: a friend or a group.
enum ChatPartner: Hashable, Identifiable {
    case friend(Friend)
    case group(ChatGroup)

    var id: UUID {
        switch self {
        case .friend(let friend): friend.id
        case .group(let group): group.id
        }
    }

    var name: String {
        switch self {
        case .friend(let friend): friend.name
        case .group(let group): group.name
        }
    }
}

extension AppData {
    /// Everything that belongs to these groups leaves this phone.
    mutating func removeGroups(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        groups.removeAll { ids.contains($0.id) }
        messages.removeAll { ids.contains($0.friendID) }
        outbox.removeAll { ids.contains($0.message.recipientID) }
        for id in ids {
            sentSlots[id] = nil
            groupDays[id] = nil
        }
    }
}

/// Group chats: several people send their check-ins into one chat. The server keeps who is in a group and
/// distributes messages; the messages themselves work as in a chat of two.
extension AppModel {
    var groups: [ChatGroup] { data.groups }
    func group(_ id: UUID) -> ChatGroup? { data.groups.first { $0.id == id } }

    func partner(_ id: UUID) -> ChatPartner? {
        if let friend = data.friends.first(where: { $0.id == id }) { return .friend(friend) }
        return group(id).map(ChatPartner.group)
    }

    /// Friends and groups, the latest chat first.
    var chats: [ChatPartner] {
        var latest: [UUID: Date] = [:]
        for message in data.messages { latest[message.friendID] = max(latest[message.friendID] ?? .distantPast, message.date) }
        for group in data.groups where latest[group.id] == nil { latest[group.id] = group.createdAt }
        return (data.groups.map(ChatPartner.group) + data.friends.map(ChatPartner.friend))
            .sorted { (latest[$0.id] ?? .distantPast) > (latest[$1.id] ?? .distantPast) }
    }

    /// Who wrote a received message (nil = my own). People who left keep a neutral name.
    func sender(of message: ChatMessage) -> Friend? {
        guard !message.fromMe else { return nil }
        return person(message.senderID ?? message.friendID, in: group(message.friendID))
    }

    func person(_ id: UUID, in group: ChatGroup?) -> Friend {
        group?.members.first { $0.id == id } ?? data.friends.first { $0.id == id }
            ?? Friend(id: id, name: "Nicht mehr dabei", colorIndex: Self.colorIndex(for: id), since: today)
    }

    /// What someone sent into the group today (nil = me).
    func groupDay(_ groupID: UUID, person: UUID?) -> PersonDay {
        guard let person else { return PersonDay(sentSlots: data.sentSlots[groupID]?[today.description] ?? [], goalMet: goalMet(on: today)) }
        return data.groupDays[groupID]?[person]?[today.description] ?? PersonDay()
    }

    func isOwner(of group: ChatGroup) -> Bool { group.isDemo || (group.ownerID != nil && group.ownerID == data.account?.userID) }

    // MARK: Changes

    /// Creates a group with friends. Demo friends make a demo group that stays on this phone.
    @discardableResult
    func createGroup(name: String, with friendIDs: Set<UUID>) async throws -> UUID {
        let members = data.friends.filter { friendIDs.contains($0.id) }
        let clean = ChatGroup.cleanName(name)
        let id = UUID()
        if members.contains(where: \.isDemo) {
            mutate { $0.groups.append(ChatGroup(id: id, name: clean, members: members, createdAt: now(), isDemo: true)) }
            return id
        }
        guard let backend, let me = data.account?.userID else { throw BackendError.notSignedIn }
        try await backend.createGroup(id: id, name: clean, people: members.map(\.id))
        mutate { $0.groups.append(ChatGroup(id: id, name: clean, members: members, ownerID: me, createdAt: now())) }
        return id
    }

    func add(_ friendIDs: Set<UUID>, to groupID: UUID) async throws {
        guard let group = group(groupID) else { return }
        let new = data.friends.filter { friend in friendIDs.contains(friend.id) && !group.members.contains { $0.id == friend.id } }
        if !group.isDemo { try await server().addToGroup(groupID, people: new.map(\.id)) }
        change(groupID) { $0.members += new }
    }

    func rename(group groupID: UUID, to name: String) async throws {
        let clean = ChatGroup.cleanName(name)
        guard let group = group(groupID), !clean.isEmpty, clean != group.name else { return }
        if !group.isDemo { try await server().renameGroup(groupID, to: clean) }
        change(groupID) { $0.name = clean }
    }

    func remove(_ person: UUID, from groupID: UUID) async throws {
        guard let group = group(groupID) else { return }
        if !group.isDemo { try await server().leaveGroup(groupID, person: person) }
        change(groupID) { $0.members.removeAll { $0.id == person } }
    }

    func leave(group groupID: UUID) async throws {
        guard let group = group(groupID) else { return }
        if !group.isDemo { try await server().leaveGroup(groupID, person: nil) }
        dropGroups([groupID])
    }

    private func server() throws -> SocialBackend {
        guard let backend, data.account != nil else { throw BackendError.notSignedIn }
        return backend
    }

    private func change(_ id: UUID, _ edit: (inout ChatGroup) -> Void) {
        mutate { data in
            if let index = data.groups.firstIndex(where: { $0.id == id }) { edit(&data.groups[index]) }
        }
    }

    // MARK: Sync

    /// The server decides who is in a group; a group I am no longer in disappears here.
    /// `before` = the groups here when the server was asked: one created since then is not in the answer yet.
    func mergeGroups(_ remote: [RemoteGroup], me: UUID, before: Set<UUID>) {
        let fresh = remote.map { group in
            let members = group.members.filter { $0.id != me }.map { member in
                Friend(id: member.id, name: member.displayName, colorIndex: Self.colorIndex(for: member.id),
                       since: LocalDay(group.createdAt, calendar: calendar))
            }
            return ChatGroup(id: group.id, name: group.name, members: members, ownerID: group.ownerID, createdAt: group.createdAt)
        }
        dropGroups(before.subtracting(fresh.map(\.id)).subtracting(data.groups.filter(\.isDemo).map(\.id)))
        // Older days are not needed: the overview only shows today.
        let keep = Set([today.description, today.adding(days: -1, calendar: calendar).description])
        let freshIDs = Set(fresh.map(\.id))
        let merged = data.groups.filter { !freshIDs.contains($0.id) } + fresh
        guard data.groups != merged || data.groupDays.values.contains(where: { $0.values.contains { !Set($0.keys).isSubset(of: keep) } })
        else { return }
        mutate { data in
            data.groups = merged
            data.groupDays = data.groupDays.mapValues { $0.mapValues { $0.filter { keep.contains($0.key) } } }
        }
    }

    private func dropGroups(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let photos = data.messages.filter { ids.contains($0.friendID) && !$0.fromMe }.compactMap(\.photoFile)
        mutate { $0.removeGroups(ids) }
        for file in photos { PhotoStore.remove(file) }
    }

    /// Blocked: what they wrote in shared groups is gone here too.
    func hideMessages(of person: UUID) {
        let photos = data.messages.filter { $0.senderID == person }.compactMap(\.photoFile)
        mutate { data in
            data.messages.removeAll { $0.senderID == person }
            for index in data.messages.indices { data.messages[index].reactions.removeAll { $0.personID == person } }
        }
        for file in photos { PhotoStore.remove(file) }
    }
}
