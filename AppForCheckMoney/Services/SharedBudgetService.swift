import Foundation
import CloudKit
import Combine
import UIKit

/// Family / couple shared budget via CloudKit zone sharing (CKShare).
/// Intentionally separate from SwiftData private CloudKit - SwiftData has no shared-DB option.
@MainActor
final class SharedBudgetService: ObservableObject {
    static let shared = SharedBudgetService()

    @Published private(set) var state: SharedBudgetState?
    @Published private(set) var isBusy = false
    @Published private(set) var pendingShare: CKShare?
    @Published var showSharingSheet = false

    /// Same container the custom `CMShare-*` zone and CKShare live in - pass this to UICloudSharingController.
    var cloudKitContainer: CKContainer { container }

    private let container = CKContainer(identifier: DataStore.cloudKitContainerID)
    private let cacheURL: URL
    private var userDisplayName = "Me"

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = dir.appendingPathComponent("CheckMoneySharedBudget", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        cacheURL = folder.appendingPathComponent("state.json")
        state = Self.loadCache(from: cacheURL)
        refreshAccountAndBootstrap()
    }

    // MARK: - Public API

    func refreshAccountAndBootstrap() {
        container.accountStatus { [weak self] status, error in
            Task { @MainActor in
                guard let self else { return }
                if status != .available {
                    self.mutateState { snap in
                        if snap == nil {
                            // Keep nil until user creates; surface unavailable when they try.
                        } else {
                            snap?.status = .unavailable
                            snap?.lastError = error.map { SharedCloudKitError.userMessage(for: $0) }
                                ?? L10n.string("share.status.unavailable")
                        }
                    }
                    return
                }
                self.fetchUserDisplayName()
                // Do not re-pull a share we already marked disconnected (stale CMShare zone).
                guard let snap = self.state,
                      snap.status == .active
                        || snap.status == .inviting
                        || snap.status == .error
                        || snap.status == .unavailable
                else { return }
                await self.validateCachedZoneOrSync()
            }
        }
    }

    /// Owner/participant: if the cached `CMShare-*` zone vanished (Dev reset / stop sharing),
    /// clear stale metadata once — never keep retrying export/import against a dead zone.
    private func validateCachedZoneOrSync() async {
        guard let snap = state, let zoneName = snap.zoneName, !zoneName.isEmpty else {
            syncFromCloud()
            return
        }
        let exists: Bool
        if snap.role == .owner {
            exists = await privateZoneExists(zoneName)
        } else {
            exists = await resolveParticipantZoneID(zoneName: zoneName) != nil
        }
        if exists {
            syncFromCloud()
        } else {
            handleStaleShareZone()
        }
    }

    /// Create a local+CloudKit shared budget root (owner). Does not invite yet.
    func createBudget(name: String, currency: AppCurrency = .byn) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }

        let available = await accountAvailable()
        guard available else {
            var snap = SharedBudgetState.empty(name: name, currency: currency)
            snap.status = .unavailable
            snap.lastError = L10n.string("share.status.unavailable")
            state = snap
            persist()
            return
        }

        var snap = SharedBudgetState.empty(name: name, currency: currency)
        snap.ownerDisplayName = userDisplayName
        snap.role = .owner
        let zoneID = CKRecordZone.ID(zoneName: "CMShare-\(snap.budgetId)", ownerName: CKCurrentUserDefaultName)
        let zone = CKRecordZone(zoneID: zoneID)
        let rootID = CKRecord.ID(recordName: "budget-\(snap.budgetId)", zoneID: zoneID)
        let root = CKRecord(recordType: SharedBudgetRecordType.budget, recordID: rootID)
        root[SharedBudgetField.budgetId] = snap.budgetId as CKRecordValue
        root[SharedBudgetField.name] = snap.name as CKRecordValue
        root[SharedBudgetField.currencyRaw] = snap.currencyRaw as CKRecordValue
        root[SharedBudgetField.createdAt] = Date() as CKRecordValue

        let share = CKShare(rootRecord: root)
        share[CKShare.SystemFieldKey.title] = snap.name as CKRecordValue
        // Private invite link (Copy Link still needs share.url after server save).
        share.publicPermission = .none

        do {
            try await save(zone: zone)
            // Root + share must land in one CKModifyRecordsOperation; use server-returned
            // CKShare so share.url is populated before UICloudSharingController.
            let saved = try await save(records: [root, share], database: container.privateCloudDatabase)
            let savedShare = saved.compactMap { $0 as? CKShare }.first ?? share
            var readyShare = savedShare
            if readyShare.url == nil {
                readyShare = try await fetchShare(recordID: share.recordID)
            }
            snap.zoneName = zoneID.zoneName
            snap.rootRecordName = rootID.recordName
            snap.shareRecordName = readyShare.recordID.recordName
            snap.shareURLString = readyShare.url?.absoluteString
            snap.status = .inviting
            snap.lastError = nil
            snap.updatedAt = .now
            state = snap
            pendingShare = readyShare
            persist()
        } catch {
            snap.status = .error
            snap.lastError = SharedCloudKitError.userMessage(for: error)
            state = snap
            persist()
        }
    }

    /// Loads the saved CKShare (with URL), re-saves root+share if needed, then shows the system sheet.
    func prepareInviteSheet() async {
        guard let snap = state, snap.role == .owner else { return }
        guard let zoneName = snap.zoneName,
              let rootName = snap.rootRecordName,
              let shareName = snap.shareRecordName
        else {
            applyCloudError(
                NSError(
                    domain: "SharedBudget",
                    code: 404,
                    userInfo: [NSLocalizedDescriptionKey: L10n.string("share.error.missingShare")]
                )
            )
            return
        }
        isBusy = true
        defer { isBusy = false }
        let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
        let shareID = CKRecord.ID(recordName: shareName, zoneID: zoneID)
        let rootID = CKRecord.ID(recordName: rootName, zoneID: zoneID)
        do {
            let share = try await ensureOwnerShareReady(
                shareID: shareID,
                rootID: rootID,
                title: snap.name
            )
            guard share.url != nil else {
                throw NSError(
                    domain: "SharedBudget",
                    code: 409,
                    userInfo: [NSLocalizedDescriptionKey: L10n.string("share.error.missingURL")]
                )
            }
            pendingShare = share
            showSharingSheet = true
            mutateState {
                $0?.shareURLString = share.url?.absoluteString
                $0?.shareRecordName = share.recordID.recordName
                $0?.lastError = nil
                $0?.status = share.participants.contains(where: {
                    $0.role != .owner && $0.acceptanceStatus == .accepted
                }) ? .active : .inviting
            }
        } catch {
            applyCloudError(error)
        }
    }

    func addTransaction(
        amount: Double,
        type: TransactionType,
        note: String?,
        categoryName: String,
        date: Date = .now
    ) async {
        guard var snap = state, snap.status == .active || snap.status == .inviting else { return }
        guard let zoneName = snap.zoneName else { return }
        isBusy = true
        defer { isBusy = false }

        let tx = SharedBudgetTransaction(
            amount: amount,
            type: type,
            note: note,
            date: date,
            categoryName: categoryName,
            createdByDisplay: userDisplayName
        )

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return }

        let recordID = CKRecord.ID(recordName: "txn-\(tx.id)", zoneID: zoneID)
        let record = CKRecord(recordType: SharedBudgetRecordType.transaction, recordID: recordID)
        record[SharedBudgetField.transactionId] = tx.id as CKRecordValue
        record[SharedBudgetField.budgetId] = snap.budgetId as CKRecordValue
        record[SharedBudgetField.amount] = tx.amount as CKRecordValue
        record[SharedBudgetField.typeRaw] = tx.typeRaw as CKRecordValue
        if let note, !note.isEmpty {
            record[SharedBudgetField.note] = note as CKRecordValue
        }
        record[SharedBudgetField.date] = tx.date as CKRecordValue
        record[SharedBudgetField.categoryName] = tx.categoryName as CKRecordValue
        record[SharedBudgetField.createdByDisplay] = tx.createdByDisplay as CKRecordValue

        let db: CKDatabase = snap.role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        do {
            try await save(records: [record], database: db)
            var stored = tx
            stored.recordName = recordID.recordName
            snap.transactions.insert(stored, at: 0)
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
        } catch {
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
        }
    }

    /// Create a family savings goal in the shared zone (visible to all participants).
    /// Does not touch the private SwiftData ledger.
    func createGoal(name: String, targetAmount: Double, note: String? = nil) async {
        guard var snap = state, snap.status == .active || snap.status == .inviting else { return }
        guard let zoneName = snap.zoneName else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, targetAmount > 0 else { return }
        isBusy = true
        defer { isBusy = false }

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return }

        let cleanedNote = note?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var goal = SharedBudgetGoal(
            name: trimmed,
            targetAmount: targetAmount,
            note: (cleanedNote?.isEmpty == false) ? cleanedNote : nil,
            createdByDisplay: userDisplayName
        )
        let recordID = CKRecord.ID(recordName: "goal-\(goal.id)", zoneID: zoneID)
        let record = CKRecord(recordType: SharedBudgetRecordType.goal, recordID: recordID)
        applyGoalFields(goal, budgetId: snap.budgetId, to: record)

        let db: CKDatabase = snap.role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        do {
            try await save(records: [record], database: db)
            goal.recordName = recordID.recordName
            snap.goals.insert(goal, at: 0)
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
        } catch {
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
        }
    }

    /// Add progress toward a shared goal. Ledger stays personal; only the shared goal record updates.
    func contribute(toGoalId goalId: String, amount: Double) async {
        guard amount > 0 else { return }
        guard var snap = state, snap.status == .active || snap.status == .inviting else { return }
        guard let zoneName = snap.zoneName else { return }
        guard let index = snap.goals.firstIndex(where: { $0.id == goalId }) else { return }
        isBusy = true
        defer { isBusy = false }

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return }
        var goal = snap.goals[index]
        goal.currentAmount = ((goal.currentAmount + amount) * 100).rounded() / 100
        goal.updatedAt = .now
        if goal.currentAmount >= goal.targetAmount {
            goal.isCompleted = true
        }

        let recordName = goal.recordName ?? "goal-\(goal.id)"
        let recordID = CKRecord.ID(recordName: recordName, zoneID: zoneID)
        let db: CKDatabase = snap.role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        do {
            let record: CKRecord
            if let existing = try? await db.record(for: recordID) {
                record = existing
            } else {
                record = CKRecord(recordType: SharedBudgetRecordType.goal, recordID: recordID)
            }
            applyGoalFields(goal, budgetId: snap.budgetId, to: record)
            try await save(records: [record], database: db)
            goal.recordName = recordID.recordName
            snap.goals[index] = goal
            snap.goals.sort { $0.updatedAt > $1.updatedAt }
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
        } catch {
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
        }
    }

    func markGoalCompleted(_ goalId: String) async {
        guard var snap = state else { return }
        guard let zoneName = snap.zoneName else { return }
        guard let index = snap.goals.firstIndex(where: { $0.id == goalId }) else { return }
        isBusy = true
        defer { isBusy = false }
        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return }

        var goal = snap.goals[index]
        goal.isCompleted = true
        goal.updatedAt = .now
        let recordName = goal.recordName ?? "goal-\(goal.id)"
        let recordID = CKRecord.ID(recordName: recordName, zoneID: zoneID)
        let db: CKDatabase = snap.role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        do {
            let record = (try? await db.record(for: recordID))
                ?? CKRecord(recordType: SharedBudgetRecordType.goal, recordID: recordID)
            applyGoalFields(goal, budgetId: snap.budgetId, to: record)
            try await save(records: [record], database: db)
            snap.goals[index] = goal
            snap.updatedAt = .now
            state = snap
            persist()
        } catch {
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
        }
    }

    func syncFromCloud() {
        Task { await pullFromCloud() }
    }

    func acceptShare(metadata: CKShare.Metadata) {
        Task { await acceptShareAsync(metadata: metadata) }
    }

    func leaveOrStopSharing() async {
        guard let snap = state else { return }
        isBusy = true
        defer { isBusy = false }

        if snap.role == .owner {
            await stopSharingAsOwner(snap)
        } else {
            await leaveAsParticipant(snap)
        }
    }

    func clearLocalAfterDisconnect() {
        state = nil
        pendingShare = nil
        try? FileManager.default.removeItem(at: cacheURL)
        NotificationCenter.default.post(name: .checkMoneySharedBudgetDidReset, object: nil)
    }

    /// Drop stale CMShare zone metadata after Zone Not Found / userDeletedZone.
    /// Does not touch the private SwiftData ledger.
    func handleStaleShareZone() {
        SharedCloudKitError.logCloudKit(
            CKError(.zoneNotFound)
        )
        mutateState { snap in
            guard snap != nil else { return }
            snap?.status = .disconnected
            snap?.zoneName = nil
            snap?.rootRecordName = nil
            snap?.shareRecordName = nil
            snap?.shareURLString = nil
            snap?.transactions = []
            snap?.goals = []
            snap?.lastError = L10n.string("share.error.missingZone")
            snap?.updatedAt = .now
        }
        pendingShare = nil
        persist()
        NotificationCenter.default.post(name: .checkMoneySharedBudgetDidReset, object: nil)
    }

    func sharingControllerDidUpdate(_ share: CKShare?) {
        guard let share else { return }
        pendingShare = share
        mutateState { snap in
            snap?.shareURLString = share.url?.absoluteString
            snap?.shareRecordName = share.recordID.recordName
            let others = share.participants.filter { $0.role != .owner }
            let accepted = others.contains { $0.acceptanceStatus == .accepted }
            if accepted {
                snap?.status = .active
                snap?.lastError = nil
            } else if snap?.status != .error && snap?.status != .unavailable {
                snap?.status = .inviting
            }
            snap?.updatedAt = .now
        }
        persist()
    }

    func sharingControllerDidFail(_ error: Error) {
        applyCloudError(error)
    }

    // MARK: - Accept / leave

    private func acceptShareAsync(metadata: CKShare.Metadata) async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                container.accept(metadata) { _, error in
                    if let error {
                        cont.resume(throwing: error)
                    } else {
                        cont.resume()
                    }
                }
            }
            let root = metadata.hierarchicalRootRecordID
            let share = metadata.share
            var snap = SharedBudgetState.empty(
                name: (share[CKShare.SystemFieldKey.title] as? String) ?? L10n.string("share.defaultName"),
                currency: .byn
            )
            snap.budgetId = root?.recordName.replacingOccurrences(of: "budget-", with: "") ?? UUID().uuidString
            snap.role = .participant
            snap.status = .active
            snap.zoneName = root?.zoneID.zoneName
            snap.rootRecordName = root?.recordName
            snap.shareRecordName = share.recordID.recordName
            snap.shareURLString = share.url?.absoluteString
            snap.ownerDisplayName = metadata.ownerIdentity.nameComponents.flatMap {
                PersonNameComponentsFormatter.localizedString(from: $0, style: .default)
            }
            snap.lastError = nil
            state = snap
            persist()
            await pullFromCloud()
        } catch {
            mutateState {
                if $0 == nil {
                    var snap = SharedBudgetState.empty(name: L10n.string("share.defaultName"), currency: .byn)
                    snap.status = .error
                    snap.lastError = SharedCloudKitError.userMessage(for: error)
                    $0 = snap
                } else {
                    $0?.status = .error
                    $0?.lastError = SharedCloudKitError.userMessage(for: error)
                }
            }
            persist()
        }
    }

    private func stopSharingAsOwner(_ snap: SharedBudgetState) async {
        guard let zoneName = snap.zoneName, let shareName = snap.shareRecordName else {
            markDisconnected()
            return
        }
        let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
        let shareID = CKRecord.ID(recordName: shareName, zoneID: zoneID)
        do {
            let share = try await fetchShare(recordID: shareID)
            // Remove participants then delete zone content locally from shared cache.
            share.publicPermission = .none
            for participant in share.participants where participant.role != .owner {
                share.removeParticipant(participant)
            }
            try await save(records: [share], database: container.privateCloudDatabase)
            try await deleteZone(zoneID)
            markDisconnected()
        } catch {
            // Still disconnect locally so the user is not stuck.
            mutateState {
                $0?.status = .disconnected
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            persist()
        }
    }

    private func leaveAsParticipant(_ snap: SharedBudgetState) async {
        guard let zoneName = snap.zoneName, let shareName = snap.shareRecordName else {
            markDisconnected()
            return
        }
        do {
            let zoneID = await resolveParticipantZoneID(zoneName: zoneName)
                ?? CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
            let shareID = CKRecord.ID(recordName: shareName, zoneID: zoneID)
            let record = try await container.sharedCloudDatabase.record(for: shareID)
            guard let share = record as? CKShare else {
                throw NSError(
                    domain: "SharedBudget",
                    code: 404,
                    userInfo: [NSLocalizedDescriptionKey: L10n.string("share.error.missingShare")]
                )
            }
            if let me = share.currentUserParticipant {
                share.removeParticipant(me)
                try await save(records: [share], database: container.sharedCloudDatabase)
            }
            markDisconnected()
        } catch {
            mutateState {
                $0?.status = .disconnected
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            persist()
        }
    }

    private func markDisconnected() {
        mutateState {
            $0?.status = .disconnected
            $0?.shareURLString = nil
            $0?.transactions = []
            $0?.goals = []
            $0?.updatedAt = .now
        }
        pendingShare = nil
        persist()
    }

    // MARK: - Sync

    private func pullFromCloud() async {
        guard var snap = state, let zoneName = snap.zoneName else { return }
        isBusy = true
        defer { isBusy = false }

        do {
            let zoneID: CKRecordZone.ID
            let db: CKDatabase
            if snap.role == .owner {
                zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
                db = container.privateCloudDatabase
            } else {
                guard let resolved = await resolveParticipantZoneID(zoneName: zoneName) else {
                    handleStaleShareZone()
                    return
                }
                zoneID = resolved
                db = container.sharedCloudDatabase
            }

            if let rootName = snap.rootRecordName {
                let rootID = CKRecord.ID(recordName: rootName, zoneID: zoneID)
                if let root = try? await db.record(for: rootID) {
                    if let name = root[SharedBudgetField.name] as? String { snap.name = name }
                    if let currency = root[SharedBudgetField.currencyRaw] as? String {
                        snap.currencyRaw = currency
                    }
                }
            }

            if let shareName = snap.shareRecordName {
                let shareID = CKRecord.ID(recordName: shareName, zoneID: zoneID)
                if let share = try? await db.record(for: shareID) as? CKShare {
                    pendingShare = share
                    snap.shareURLString = share.url?.absoluteString
                    let others = share.participants.filter { $0.role != .owner }
                    let accepted = others.contains { $0.acceptanceStatus == .accepted }
                    if snap.role == .owner {
                        snap.status = accepted ? .active : .inviting
                    } else {
                        snap.status = .active
                    }
                }
            }

            // Zone fetch avoids CKQuery index requirements on custom fields.
            let records = try await fetchAllRecords(in: zoneID, database: db)
            var txs: [SharedBudgetTransaction] = []
            var goals: [SharedBudgetGoal] = []
            for record in records {
                switch record.recordType {
                case SharedBudgetRecordType.transaction:
                    guard let id = record[SharedBudgetField.transactionId] as? String,
                          let amount = record[SharedBudgetField.amount] as? Double,
                          let typeRaw = record[SharedBudgetField.typeRaw] as? String
                    else { continue }
                    let tx = SharedBudgetTransaction(
                        id: id,
                        amount: amount,
                        type: TransactionType(rawValue: typeRaw) ?? .expense,
                        note: record[SharedBudgetField.note] as? String,
                        date: (record[SharedBudgetField.date] as? Date) ?? .now,
                        categoryName: (record[SharedBudgetField.categoryName] as? String) ?? "",
                        createdByDisplay: (record[SharedBudgetField.createdByDisplay] as? String) ?? "",
                        recordName: record.recordID.recordName
                    )
                    txs.append(tx)
                case SharedBudgetRecordType.goal:
                    if let goal = decodeGoal(from: record) {
                        goals.append(goal)
                    }
                default:
                    continue
                }
            }
            snap.transactions = txs.sorted { $0.date > $1.date }
            snap.goals = goals.sorted { $0.updatedAt > $1.updatedAt }
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                handleStaleShareZone()
                return
            }
            mutateState {
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
                if $0?.status != .disconnected {
                    $0?.status = .error
                }
            }
            persist()
        }
    }

    private func resolveZoneID(for snap: SharedBudgetState, zoneName: String) async -> CKRecordZone.ID? {
        if snap.role == .owner {
            let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
            // Cheap existence check so writes do not keep hammering a deleted Dev zone.
            if await privateZoneExists(zoneName) {
                return zoneID
            }
            handleStaleShareZone()
            return nil
        }
        if let resolved = await resolveParticipantZoneID(zoneName: zoneName) {
            return resolved
        }
        handleStaleShareZone()
        return nil
    }

    private func privateZoneExists(_ zoneName: String) async -> Bool {
        do {
            let zones = try await container.privateCloudDatabase.allRecordZones()
            return zones.contains { $0.zoneID.zoneName == zoneName }
        } catch {
            // Network blip: do not treat as deleted; let the next sync decide.
            if SharedCloudKitError.isMissingZone(error) { return false }
            return true
        }
    }

    private func applyGoalFields(_ goal: SharedBudgetGoal, budgetId: String, to record: CKRecord) {
        record[SharedBudgetField.goalId] = goal.id as CKRecordValue
        record[SharedBudgetField.budgetId] = budgetId as CKRecordValue
        record[SharedBudgetField.name] = goal.name as CKRecordValue
        record[SharedBudgetField.targetAmount] = goal.targetAmount as CKRecordValue
        record[SharedBudgetField.currentAmount] = goal.currentAmount as CKRecordValue
        record[SharedBudgetField.createdByDisplay] = goal.createdByDisplay as CKRecordValue
        record[SharedBudgetField.isCompleted] = (goal.isCompleted ? 1 : 0) as CKRecordValue
        record[SharedBudgetField.createdAt] = goal.createdAt as CKRecordValue
        record[SharedBudgetField.updatedAt] = goal.updatedAt as CKRecordValue
        if let note = goal.note, !note.isEmpty {
            record[SharedBudgetField.note] = note as CKRecordValue
        }
    }

    private func decodeGoal(from record: CKRecord) -> SharedBudgetGoal? {
        guard let id = record[SharedBudgetField.goalId] as? String,
              let name = record[SharedBudgetField.name] as? String,
              let target = record[SharedBudgetField.targetAmount] as? Double
        else { return nil }
        let current = (record[SharedBudgetField.currentAmount] as? Double) ?? 0
        let completedFlag = record[SharedBudgetField.isCompleted]
        let isCompleted: Bool
        if let number = completedFlag as? Int64 {
            isCompleted = number != 0
        } else if let number = completedFlag as? Int {
            isCompleted = number != 0
        } else if let flag = completedFlag as? Bool {
            isCompleted = flag
        } else {
            isCompleted = current >= target && target > 0
        }
        return SharedBudgetGoal(
            id: id,
            name: name,
            targetAmount: target,
            currentAmount: current,
            note: record[SharedBudgetField.note] as? String,
            createdByDisplay: (record[SharedBudgetField.createdByDisplay] as? String) ?? "",
            isCompleted: isCompleted,
            createdAt: (record[SharedBudgetField.createdAt] as? Date) ?? .now,
            updatedAt: (record[SharedBudgetField.updatedAt] as? Date) ?? .now,
            recordName: record.recordID.recordName
        )
    }

    // MARK: - CloudKit helpers

    private func accountAvailable() async -> Bool {
        await withCheckedContinuation { cont in
            container.accountStatus { status, _ in
                cont.resume(returning: status == .available)
            }
        }
    }

    private func fetchUserDisplayName() {
        container.fetchUserRecordID { [weak self] recordID, _ in
            guard let self, let recordID else { return }
            self.container.discoverUserIdentity(withUserRecordID: recordID) { identity, _ in
                Task { @MainActor in
                    if let components = identity?.nameComponents {
                        let name = PersonNameComponentsFormatter.localizedString(from: components, style: .default)
                        if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            self.userDisplayName = name
                        }
                    }
                }
            }
        }
    }

    private func save(zone: CKRecordZone) async throws {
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

    private func deleteZone(_ zoneID: CKRecordZone.ID) async throws {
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

    /// Saves records and returns the server copies (CKShare.url is only reliable on those).
    @discardableResult
    private func save(records: [CKRecord], database: CKDatabase) async throws -> [CKRecord] {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[CKRecord], Error>) in
            var saved: [CKRecord] = []
            let op = CKModifyRecordsOperation(recordsToSave: records, recordIDsToDelete: nil)
            op.savePolicy = .changedKeys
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

    /// Refetch share; if `url` is still nil, re-save root+share together so Copy Link works.
    private func ensureOwnerShareReady(
        shareID: CKRecord.ID,
        rootID: CKRecord.ID,
        title: String
    ) async throws -> CKShare {
        var share = try await fetchShare(recordID: shareID)
        share[CKShare.SystemFieldKey.title] = title as CKRecordValue
        if share.url != nil {
            return share
        }
        let root = try await container.privateCloudDatabase.record(for: rootID)
        let saved = try await save(records: [root, share], database: container.privateCloudDatabase)
        if let fromSave = saved.compactMap({ $0 as? CKShare }).first, fromSave.url != nil {
            return fromSave
        }
        return try await fetchShare(recordID: shareID)
    }

    private func applyCloudError(_ error: Error) {
        if SharedCloudKitError.isMissingZone(error) {
            handleStaleShareZone()
            return
        }
        let message = SharedCloudKitError.userMessage(for: error)
        mutateState {
            if $0?.status != .disconnected {
                $0?.status = .error
            }
            $0?.lastError = message
        }
    }

    private func fetchShare(recordID: CKRecord.ID) async throws -> CKShare {
        try await withCheckedThrowingContinuation { cont in
            container.privateCloudDatabase.fetch(withRecordID: recordID) { record, error in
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

    private func resolveParticipantZoneID(zoneName: String) async -> CKRecordZone.ID? {
        do {
            let zones = try await container.sharedCloudDatabase.allRecordZones()
            return zones.first(where: { $0.zoneID.zoneName == zoneName })?.zoneID
        } catch {
            return nil
        }
    }

    private func fetchAllRecords(in zoneID: CKRecordZone.ID, database: CKDatabase) async throws -> [CKRecord] {
        try await withCheckedThrowingContinuation { cont in
            var collected: [CKRecord] = []
            var config = CKFetchRecordZoneChangesOperation.ZoneConfiguration()
            // nil token = full zone dump (MVP; fine for small shared ledgers).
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

    // MARK: - Persistence

    private func mutateState(_ body: (inout SharedBudgetState?) -> Void) {
        var snap = state
        body(&snap)
        state = snap
        persist()
    }

    private func persist() {
        guard let state else {
            try? FileManager.default.removeItem(at: cacheURL)
            return
        }
        do {
            let data = try JSONEncoder().encode(state)
            try data.write(to: cacheURL, options: [.atomic])
        } catch {
            // Cache is best-effort; CloudKit remains source of truth when online.
        }
    }

    private static func loadCache(from url: URL) -> SharedBudgetState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SharedBudgetState.self, from: data)
    }
}

extension Notification.Name {
    /// Posted when shared-budget cache / zone metadata is cleared (Dev reset, stop sharing).
    /// Listeners may wipe additive `MoneySpace` share mirrors; private ledger is untouched.
    static let checkMoneySharedBudgetDidReset = Notification.Name("checkMoneySharedBudgetDidReset")
}
