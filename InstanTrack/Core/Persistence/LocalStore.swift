import Foundation
import Observation
import SwiftData
import InstanTrackKit

/// Local-first storage for one signed-in user.
///
/// Every write goes to SwiftData synchronously (the UI never waits for the
/// network) and, when cloud sync is enabled, into the outbox. All reads are
/// scoped to `userId`, so data of other accounts on the device is never shown.
@MainActor
@Observable
final class LocalStore {
    let context: ModelContext
    let userId: UUID
    let isSyncEnabled: Bool

    /// Incremented on every write; views read it to refresh derived data.
    private(set) var revision = 0
    /// Called after local writes so the sync engine can schedule an upload.
    @ObservationIgnored var onLocalChange: (() -> Void)?

    @ObservationIgnored private let encoder = SyncCoding.makeEncoder()
    @ObservationIgnored private let decoder = SyncCoding.makeDecoder()

    init(context: ModelContext, userId: UUID, isSyncEnabled: Bool) {
        self.context = context
        self.userId = userId
        self.isSyncEnabled = isSyncEnabled
    }

    // MARK: Writes

    /// Inserts or updates a value locally and queues it for upload.
    @discardableResult
    func save<T: SyncableValue>(_ value: T, now: Date = .now) -> T {
        var value = value
        value.updatedAt = now
        write(value, operation: nil)
        return value
    }

    /// Soft delete: the row is kept with `deleted_at` so the deletion syncs.
    func softDelete<T: SyncableValue>(_ value: T, now: Date = .now) {
        var value = value
        value.deletedAt = now
        value.updatedAt = now
        write(value, operation: .delete)
    }

    private func write<T: SyncableValue>(_ value: T, operation: SyncOperation?) {
        let payload: Data
        do {
            payload = try encoder.encode(value)
        } catch {
            AppLog.persistence.error("Encoding \(T.entityType.rawValue, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            assertionFailure("Encoding failed: \(error)")
            return
        }
        let key = CachedRecord.makeKey(T.entityType, value.id)
        let state: SyncState = isSyncEnabled ? .pending : .localOnly
        let isNew: Bool
        if let record = record(forKey: key) {
            isNew = false
            record.parentId = value.parentId
            record.sortDate = value.sortDate
            record.updatedAt = value.updatedAt
            record.deletedAt = value.deletedAt
            record.payload = payload
            record.syncState = state
        } else {
            isNew = true
            context.insert(CachedRecord(
                key: key, id: value.id, entityType: T.entityType, userId: userId, parentId: value.parentId,
                sortDate: value.sortDate, updatedAt: value.updatedAt, deletedAt: value.deletedAt,
                syncState: state, payload: payload
            ))
        }
        if isSyncEnabled {
            enqueue(T.entityType, id: value.id, operation: operation ?? (isNew ? .insert : .update))
        }
        persist()
        revision += 1
        onLocalChange?()
    }

    private func enqueue(_ type: SyncEntityType, id: UUID, operation: SyncOperation) {
        let key = CachedRecord.makeKey(type, id)
        var descriptor = FetchDescriptor<SyncQueueItem>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first {
            // Coalesce: keep queue position (parents stay ahead of children), refresh the operation.
            if existing.operation != .insert || operation == .delete {
                existing.operationRaw = operation.rawValue
            }
            existing.nextAttemptAt = nil
        } else {
            context.insert(SyncQueueItem(userId: userId, entityType: type, entityId: id, operation: operation))
        }
    }

    func persist() {
        do {
            try context.save()
        } catch {
            AppLog.persistence.error("Saving failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Reads

    func all<T: SyncableValue>(_ type: T.Type, includeDeleted: Bool = false) -> [T] {
        let raw = T.entityType.rawValue
        let uid = userId
        let descriptor = FetchDescriptor<CachedRecord>(
            predicate: #Predicate { $0.entityTypeRaw == raw && $0.userId == uid },
            sortBy: [SortDescriptor(\.sortDate)]
        )
        return decode(fetch(descriptor), includeDeleted: includeDeleted)
    }

    func children<T: SyncableValue>(_ type: T.Type, of parentIds: [UUID], includeDeleted: Bool = false) -> [T] {
        guard !parentIds.isEmpty else { return [] }
        let raw = T.entityType.rawValue
        let uid = userId
        let wanted = Set(parentIds)
        let descriptor = FetchDescriptor<CachedRecord>(
            predicate: #Predicate { $0.entityTypeRaw == raw && $0.userId == uid },
            sortBy: [SortDescriptor(\.sortDate)]
        )
        let records = fetch(descriptor).filter { $0.parentId.map(wanted.contains) ?? false }
        return decode(records, includeDeleted: includeDeleted)
    }

    func value<T: SyncableValue>(_ type: T.Type, id: UUID) -> T? {
        guard let record = record(forKey: CachedRecord.makeKey(T.entityType, id)), record.userId == userId else {
            return nil
        }
        return try? decoder.decode(T.self, from: record.payload)
    }

    func recent<T: SyncableValue>(_ type: T.Type, since date: Date) -> [T] {
        let raw = T.entityType.rawValue
        let uid = userId
        let descriptor = FetchDescriptor<CachedRecord>(
            predicate: #Predicate { $0.entityTypeRaw == raw && $0.userId == uid && $0.sortDate >= date },
            sortBy: [SortDescriptor(\.sortDate)]
        )
        return decode(fetch(descriptor), includeDeleted: false)
    }

    private func decode<T: SyncableValue>(_ records: [CachedRecord], includeDeleted: Bool) -> [T] {
        records.compactMap { record in
            guard includeDeleted || record.deletedAt == nil else { return nil }
            do {
                return try decoder.decode(T.self, from: record.payload)
            } catch {
                AppLog.persistence.error("Decoding \(record.entityTypeRaw, privacy: .public) failed")
                return nil
            }
        }
    }

    private func fetch(_ descriptor: FetchDescriptor<CachedRecord>) -> [CachedRecord] {
        (try? context.fetch(descriptor)) ?? []
    }

    func record(forKey key: String) -> CachedRecord? {
        var descriptor = FetchDescriptor<CachedRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: Sync support

    func queuedItems(now: Date = .now, limit: Int = 200) -> [SyncQueueItem] {
        let uid = userId
        var descriptor = FetchDescriptor<SyncQueueItem>(
            predicate: #Predicate { $0.userId == uid },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        descriptor.fetchLimit = limit
        return ((try? context.fetch(descriptor)) ?? []).filter { ($0.nextAttemptAt ?? .distantPast) <= now }
    }

    func pendingCount() -> Int {
        let uid = userId
        return (try? context.fetchCount(FetchDescriptor<SyncQueueItem>(predicate: #Predicate { $0.userId == uid }))) ?? 0
    }

    func payload(for item: SyncQueueItem) -> Data? {
        guard let type = item.entityType else { return nil }
        return record(forKey: CachedRecord.makeKey(type, item.entityId))?.payload
    }

    /// Removes the outbox item after a successful upload – unless the record changed meanwhile.
    func markUploaded(_ item: SyncQueueItem, uploadedPayload: Data) {
        guard let type = item.entityType,
              let record = record(forKey: CachedRecord.makeKey(type, item.entityId)) else {
            context.delete(item)
            persist()
            return
        }
        if record.payload == uploadedPayload {
            record.syncState = .synced
            context.delete(item)
        }
        persist()
    }

    func markFailed(_ item: SyncQueueItem, error: String, now: Date = .now) {
        item.retryCount += 1
        item.lastError = String(error.prefix(300))
        // Exponential backoff, capped at 30 minutes. Items are never dropped.
        let delay = min(1_800, pow(2, Double(min(item.retryCount, 11))))
        item.nextAttemptAt = now.addingTimeInterval(delay)
        persist()
    }

    enum RemoteApplyResult: Equatable { case inserted, updated, keptLocal, unchanged }

    /// Applies a pulled server row with last-write-wins on `updatedAt`.
    /// Local rows with pending changes that are newer than the server version are kept.
    @discardableResult
    func applyRemote<T: SyncableValue>(_ value: T) -> RemoteApplyResult {
        guard let payload = try? encoder.encode(value) else { return .unchanged }
        let key = CachedRecord.makeKey(T.entityType, value.id)
        if let record = record(forKey: key) {
            if record.payload == payload {
                if record.syncState == .pending { return .unchanged }
                record.syncState = .synced
                return .unchanged
            }
            if record.syncState == .pending && record.updatedAt > value.updatedAt {
                AppLog.sync.notice("Conflict on \(T.entityType.rawValue, privacy: .public): kept newer local version")
                return .keptLocal
            }
            record.parentId = value.parentId
            record.sortDate = value.sortDate
            record.updatedAt = value.updatedAt
            record.deletedAt = value.deletedAt
            record.payload = payload
            record.syncState = .synced
            revision += 1
            return .updated
        }
        context.insert(CachedRecord(
            key: key, id: value.id, entityType: T.entityType, userId: userId, parentId: value.parentId,
            sortDate: value.sortDate, updatedAt: value.updatedAt, deletedAt: value.deletedAt,
            syncState: .synced, payload: payload
        ))
        revision += 1
        return .inserted
    }

    /// Removes all local data of this user (used after account deletion).
    func eraseAllLocalData() {
        let uid = userId
        try? context.delete(model: CachedRecord.self, where: #Predicate { $0.userId == uid })
        try? context.delete(model: SyncQueueItem.self, where: #Predicate { $0.userId == uid })
        persist()
        revision += 1
    }
}
