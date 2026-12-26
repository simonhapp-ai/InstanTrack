import UIKit
import InstanTrackKit

/// Profile picture and Track Score. The picture is saved here first; friends see it once it reached the server.
extension AppModel {
    var myAvatar: UIImage? { AvatarStore.shared.image(AvatarStore.me, version: data.avatarVersion) }

    /// One point per photo and person it was sent to. The server counts, photos still waiting here are added.
    var trackScore: Int {
        let waiting = data.outbox.filter { $0.photoFile != nil && $0.message.photoPath != nil }
            .reduce(0) { $0 + ($1.message.groupID.flatMap(group)?.members.count ?? 1) }
        return (data.account?.score ?? 0) + waiting
    }

    func setAvatar(_ photo: UIImage) {
        guard let jpeg = AvatarStore.jpeg(from: photo) else { return }
        let version = UUID().uuidString
        AvatarStore.shared.save(jpeg, person: AvatarStore.me, version: version)
        mutate { $0.avatarVersion = version; $0.avatarPending = true }
        Task { await syncAvatar() }
    }

    func removeAvatar() {
        AvatarStore.shared.remove(AvatarStore.me)
        mutate { $0.avatarVersion = nil; $0.avatarPending = true }
        Task { await syncAvatar() }
    }

    /// Sends a changed picture. Offline it stays pending for the next sync.
    private func syncAvatar() async {
        guard let backend, let me = data.account?.userID, data.avatarPending else { return }
        let version = data.avatarVersion
        let image = version.flatMap { AvatarStore.shared.jpegData(AvatarStore.me, version: $0) }
        let saved: String?
        do { saved = try await backend.setAvatar(image, me: me) } catch { return }
        // Changed again in the meantime: the newer one is still pending.
        guard data.avatarVersion == version, data.account?.userID == me else { return }
        mutate { $0.avatarPending = false; $0.account?.avatarAt = saved }
    }

    /// My score and picture (maybe changed on another phone), then the pictures of friends and group members.
    func syncProfiles() async {
        guard let backend, let me = data.account?.userID else { return }
        await syncAvatar()
        if let mine = try? await backend.myProfile(), data.account?.userID == me {
            if data.account?.score != mine.score { mutate { $0.account?.score = mine.score } }
            if !data.avatarPending, data.account?.avatarAt != mine.avatarAt { await loadMine(mine.avatarAt, me: me, backend: backend) }
        }
        var wanted: [UUID: String] = [:]
        for person in data.friends + data.groups.flatMap(\.members) { if let version = person.avatarAt { wanted[person.id] = version } }
        AvatarStore.shared.keep(only: Set(wanted.keys.map(Self.avatarKey) + [AvatarStore.me]))
        for (id, version) in wanted where !AvatarStore.shared.has(Self.avatarKey(id), version: version) {
            guard let jpeg = try? await backend.avatar(of: id) else { continue }
            AvatarStore.shared.save(jpeg, person: Self.avatarKey(id), version: version)
        }
    }

    private func loadMine(_ version: String?, me: UUID, backend: SocialBackend) async {
        if let version {
            guard let jpeg = try? await backend.avatar(of: me), !data.avatarPending, data.account?.userID == me else { return }
            AvatarStore.shared.save(jpeg, person: AvatarStore.me, version: version)
        } else {
            AvatarStore.shared.remove(AvatarStore.me)
        }
        mutate { $0.avatarVersion = version; $0.account?.avatarAt = version }
    }

    static func avatarKey(_ id: UUID) -> String { id.uuidString.lowercased() }
}
