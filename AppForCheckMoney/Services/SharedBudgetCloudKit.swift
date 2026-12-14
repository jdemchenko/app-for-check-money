import Foundation
import CloudKit

/// CloudKit I/O for the family shared budget. Runs off the main actor so create/invite
/// do not freeze the UI (keyboard, black frame after system sheet).
actor SharedBudgetCloudKit {
    /// Nonisolated so MainActor callers can read the container / DB handles without hopping.
    nonisolated let container: CKContainer

    init(containerID: String) {
        container = CKContainer(identifier: containerID)
    }

    func accountAvailable() async -> Bool {
        await withCheckedContinuation { cont in
            container.accountStatus { status, _ in
                cont.resume(returning: status == .available)
            }
        }
    }

    func fetchUserDisplayName() async -> String? {
        await withCheckedContinuation { cont in
            container.fetchUserRecordID { recordID, _ in
                guard let recordID else {
                    cont.resume(returning: nil)
                    return
                }
                self.container.discoverUserIdentity(withUserRecordID: recordID) { identity, _ in
                    if let components = identity?.nameComponents {
                        let name = PersonNameComponentsFormatter.localizedString(
                            from: components,
                            style: .default
                        )
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        cont.resume(returning: trimmed.isEmpty ? nil : trimmed)
                    } else {
                        cont.resume(returning: nil)
                    }
                }
            }
        }
    }

    func save(zone: CKRecordZone) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let op = CKModifyRecordZonesOperation(recordZonesToSave: [zone], recordZoneIDsToDelete: nil)
            op.modifyRecordZonesResultBlock = { result in
                switch result {
                case .success: cont.resume()
                case .failure(let error): cont.resume(throwing: error)
                }
            }
            container.privateCloudDatabase.add(op)
        }
    }

    func deleteZone(_ zoneID: CKRecordZone.ID) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let op = CKModifyRecordZonesOperation(recordZonesToSave: nil, recordZoneIDsToDelete: [zoneID])
            op.modifyRecordZonesResultBlock = { result in
                switch result {
                case .success: cont.resume()
                case .failure(let error): cont.resume(throwing: error)
                }
            }
            container.privateCloudDatabase.add(op)
        }
    }

    @discardableResult
    func save(records: [CKRecord], database: CKDatabase) async throws -> [CKRecord] {
        try await modify(recordsToSave: records, recordIDsToDelete: nil, database: database)
    }

    func delete(recordIDs: [CKRecord.ID], database: CKDatabase) async throws {
        guard !recordIDs.isEmpty else { return }
        _ = try await modify(recordsToSave: nil, recordIDsToDelete: recordIDs, database: database)
    }

    /// Atomic save+delete in one `CKModifyRecordsOperation` (contribute reverse / money-trust).
    @discardableResult
    func modify(
        recordsToSave: [CKRecord]?,
        recordIDsToDelete: [CKRecord.ID]?,
        database: CKDatabase
    ) async throws -> [CKRecord] {
        let saves = recordsToSave ?? []
        let deletes = recordIDsToDelete ?? []
        guard !saves.isEmpty || !deletes.isEmpty else { return [] }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[CKRecord], Error>) in
            var saved: [CKRecord] = []
            let op = CKModifyRecordsOperation(
                recordsToSave: saves.isEmpty ? nil : saves,
                recordIDsToDelete: deletes.isEmpty ? nil : deletes
            )
            // `.allKeys` keeps hierarchical `parent` (share membership) — `.changedKeys`
            // has dropped parent links on child CMShared* records in the wild.
            op.savePolicy = .allKeys
            op.perRecordSaveBlock = { _, result in
                if case .success(let record) = result {
                    saved.append(record)
                }
            }
            op.modifyRecordsResultBlock = { result in
                switch result {
                case .success:
                    cont.resume(returning: saved)
                case .failure(let error):
                    cont.resume(throwing: error)
                }
            }
            database.add(op)
        }
    }

    func fetchShare(recordID: CKRecord.ID, database: CKDatabase? = nil) async throws -> CKShare {
        let db = database ?? container.privateCloudDatabase
        return try await withCheckedThrowingContinuation { cont in
            db.fetch(withRecordID: recordID) { record, error in
                if let error {
                    cont.resume(throwing: error)
                } else if let share = record as? CKShare {
                    cont.resume(returning: share)
                } else {
                    cont.resume(
                        throwing: NSError(
                            domain: "SharedBudget",
                            code: 404,
                            userInfo: [NSLocalizedDescriptionKey: L10n.string("share.error.missingShare")]
                        )
                    )
                }
            }
        }
    }

    func fetchRecord(recordID: CKRecord.ID, database: CKDatabase) async throws -> CKRecord {
        try await database.record(for: recordID)
    }

    func privateZoneExists(_ zoneName: String) async -> Bool {
        do {
            let zones = try await container.privateCloudDatabase.allRecordZones()
            return zones.contains { $0.zoneID.zoneName == zoneName }
        } catch {
            if SharedCloudKitError.isMissingZone(error) { return false }
            // Network blip: do not treat as deleted.
            return true
        }
    }

    /// Participant shared-DB zone lookup. Network failures must not look like "zone gone".
    enum ParticipantZoneLookup: Equatable {
        case found(CKRecordZone.ID)
        case missing
        case indeterminate
    }

    func lookupParticipantZone(zoneName: String) async -> ParticipantZoneLookup {
        do {
            let zones = try await container.sharedCloudDatabase.allRecordZones()
            if let match = zones.first(where: { $0.zoneID.zoneName == zoneName }) {
                return .found(match.zoneID)
            }
            return .missing
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                return .missing
            }
            SharedCloudKitError.logCloudKit(error)
            return .indeterminate
        }
    }

    func resolveParticipantZoneID(zoneName: String) async -> CKRecordZone.ID? {
        if case .found(let zoneID) = await lookupParticipantZone(zoneName: zoneName) {
            return zoneID
        }
        return nil
    }

    func fetchAllRecords(in zoneID: CKRecordZone.ID, database: CKDatabase) async throws -> [CKRecord] {
        try await withCheckedThrowingContinuation { cont in
            var collected: [CKRecord] = []
            var config = CKFetchRecordZoneChangesOperation.ZoneConfiguration()
            config.previousServerChangeToken = nil
            let op = CKFetchRecordZoneChangesOperation(
                recordZoneIDs: [zoneID],
                configurationsByRecordZoneID: [zoneID: config]
            )
            op.recordWasChangedBlock = { _, result in
                if case .success(let record) = result {
                    collected.append(record)
                }
            }
            op.fetchRecordZoneChangesResultBlock = { result in
                switch result {
                case .success:
                    cont.resume(returning: collected)
                case .failure(let error):
                    cont.resume(throwing: error)
                }
            }
            database.add(op)
        }
    }

    /// Accept into the container named by the invite metadata (not a hard-coded default).
    func accept(_ metadata: CKShare.Metadata) async throws {
        let target = CKContainer(identifier: metadata.containerIdentifier)
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let op = CKAcceptSharesOperation(shareMetadatas: [metadata])
            op.perShareResultBlock = { _, result in
                if case .failure(let error) = result {
                    SharedCloudKitError.logCloudKit(error)
                }
            }
            op.acceptSharesResultBlock = { result in
                switch result {
                case .success:
                    cont.resume()
                case .failure(let error):
                    cont.resume(throwing: error)
                }
            }
            // Must run on the metadata container so Production shares land in the right DB.
            target.add(op)
        }
    }

    /// Silent push when the shared database changes (participant + owner co-editing).
    func ensureSharedDatabaseSubscription() async {
        let subscriptionID = "cm-shared-budget-database"
        let subscription = CKDatabaseSubscription(subscriptionID: subscriptionID)
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        subscription.notificationInfo = info
        do {
            _ = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<CKSubscription, Error>) in
                let op = CKModifySubscriptionsOperation(
                    subscriptionsToSave: [subscription],
                    subscriptionIDsToDelete: nil
                )
                var saved: CKSubscription?
                op.perSubscriptionSaveBlock = { _, result in
                    if case .success(let sub) = result {
                        saved = sub
                    }
                }
                op.modifySubscriptionsResultBlock = { result in
                    switch result {
                    case .success:
                        cont.resume(returning: saved ?? subscription)
                    case .failure(let error):
                        cont.resume(throwing: error)
                    }
                }
                container.sharedCloudDatabase.add(op)
            }
        } catch {
            // Soft-fail: pull-on-foreground still works without the subscription.
            SharedCloudKitError.logCloudKit(error)
        }
    }

    /// Refetch share; if `url` is still nil, re-save root+share together so Copy Link works.
    func ensureOwnerShareReady(
        shareID: CKRecord.ID,
        rootID: CKRecord.ID,
        title: String
    ) async throws -> CKShare {
        var share = try await fetchShare(recordID: shareID)
        share[CKShare.SystemFieldKey.title] = title as CKRecordValue
        if share.url != nil {
            return share
        }
        let root = try await fetchRecord(recordID: rootID, database: container.privateCloudDatabase)
        let saved = try await save(records: [root, share], database: container.privateCloudDatabase)
        if let fromSave = saved.compactMap({ $0 as? CKShare }).first, fromSave.url != nil {
            return fromSave
        }
        return try await fetchShare(recordID: shareID)
    }

    nonisolated var privateDatabase: CKDatabase { container.privateCloudDatabase }
    nonisolated var sharedDatabase: CKDatabase { container.sharedCloudDatabase }
    nonisolated var ckContainer: CKContainer { container }
}
