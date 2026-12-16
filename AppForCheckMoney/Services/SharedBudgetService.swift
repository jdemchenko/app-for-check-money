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
    /// True while UICloudSharingController is on screen (blocks re-tap).
    @Published private(set) var isPresentingShareUI = false
    /// Kept for older call sites; invite UI no longer uses a SwiftUI sheet host.
    @Published var showSharingSheet = false
    /// Last CKShare accept attempt (source + outcome) for the Shared Budget screen.
    @Published private(set) var lastAcceptDiagnostic: String?

    /// Same container the custom `CMShare-*` zone and CKShare live in.
    var cloudKitContainer: CKContainer { cloud.ckContainer }

    private let cloud: SharedBudgetCloudKit
    private let cacheURL: URL
    private var userDisplayName = "Me"
    /// Dedupes AppDelegate + SceneDelegate both receiving the same cold-start metadata.
    private var acceptingShareRecordNames = Set<String>()
    /// Production may lack additive fields until Deploy — omit after unknown-field fail (V3-P0-1 / V4-P0-OPS-3).
    /// Sticky flags clear on build bump, TTL, or successful save that stamped the field (V4-P1-STICKY).
    private static let linkedGoalIdUnsupportedKey = "cm.shared.linkedGoalId.unsupported"
    private static let linkedGoalIdUnsupportedAtKey = "cm.shared.linkedGoalId.unsupported.at"
    private static let linkedGoalIdUnsupportedBuildKey = "cm.shared.linkedGoalId.unsupported.build"
    private static let symbolNameUnsupportedKey = "cm.shared.symbolName.unsupported"
    private static let symbolNameUnsupportedAtKey = "cm.shared.symbolName.unsupported.at"
    private static let symbolNameUnsupportedBuildKey = "cm.shared.symbolName.unsupported.build"
    /// Re-probe after Deploy without forcing app reinstall.
    private static let additiveFieldUnsupportedTTL: TimeInterval = 24 * 60 * 60

    private var linkedGoalIdSupported: Bool {
        refreshAdditiveUnsupportedFlag(
            flagKey: Self.linkedGoalIdUnsupportedKey,
            atKey: Self.linkedGoalIdUnsupportedAtKey,
            buildKey: Self.linkedGoalIdUnsupportedBuildKey
        )
        return !UserDefaults.standard.bool(forKey: Self.linkedGoalIdUnsupportedKey)
    }

    private var symbolNameSupported: Bool {
        refreshAdditiveUnsupportedFlag(
            flagKey: Self.symbolNameUnsupportedKey,
            atKey: Self.symbolNameUnsupportedAtKey,
            buildKey: Self.symbolNameUnsupportedBuildKey
        )
        return !UserDefaults.standard.bool(forKey: Self.symbolNameUnsupportedKey)
    }

    private func refreshAdditiveUnsupportedFlag(flagKey: String, atKey: String, buildKey: String) {
        guard UserDefaults.standard.bool(forKey: flagKey) else { return }
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let storedBuild = UserDefaults.standard.string(forKey: buildKey) ?? ""
        if !build.isEmpty, storedBuild != build {
            clearAdditiveUnsupportedFlag(flagKey: flagKey, atKey: atKey, buildKey: buildKey)
            return
        }
        let stampedAt = UserDefaults.standard.double(forKey: atKey)
        if stampedAt > 0,
           Date().timeIntervalSince1970 - stampedAt >= Self.additiveFieldUnsupportedTTL {
            clearAdditiveUnsupportedFlag(flagKey: flagKey, atKey: atKey, buildKey: buildKey)
        }
    }

    private func markAdditiveUnsupportedFlag(flagKey: String, atKey: String, buildKey: String) {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: flagKey)
        defaults.set(Date().timeIntervalSince1970, forKey: atKey)
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        defaults.set(build, forKey: buildKey)
    }

    private func clearAdditiveUnsupportedFlag(flagKey: String, atKey: String, buildKey: String) {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: flagKey)
        defaults.removeObject(forKey: atKey)
        defaults.removeObject(forKey: buildKey)
    }

    private func markLinkedGoalIdUnsupported() {
        markAdditiveUnsupportedFlag(
            flagKey: Self.linkedGoalIdUnsupportedKey,
            atKey: Self.linkedGoalIdUnsupportedAtKey,
            buildKey: Self.linkedGoalIdUnsupportedBuildKey
        )
    }

    private func clearLinkedGoalIdUnsupported() {
        clearAdditiveUnsupportedFlag(
            flagKey: Self.linkedGoalIdUnsupportedKey,
            atKey: Self.linkedGoalIdUnsupportedAtKey,
            buildKey: Self.linkedGoalIdUnsupportedBuildKey
        )
    }

    private func markSymbolNameUnsupported() {
        markAdditiveUnsupportedFlag(
            flagKey: Self.symbolNameUnsupportedKey,
            atKey: Self.symbolNameUnsupportedAtKey,
            buildKey: Self.symbolNameUnsupportedBuildKey
        )
    }

    private func clearSymbolNameUnsupported() {
        clearAdditiveUnsupportedFlag(
            flagKey: Self.symbolNameUnsupportedKey,
            atKey: Self.symbolNameUnsupportedAtKey,
            buildKey: Self.symbolNameUnsupportedBuildKey
        )
    }

    private init() {
        cloud = SharedBudgetCloudKit(containerID: DataStore.cloudKitContainerID)
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = dir.appendingPathComponent("CheckMoneySharedBudget", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        cacheURL = folder.appendingPathComponent("state.json")
        // 1.x hides the product. Cache stays on disk for a later flip and for wipe/leave.
        guard ProductFeatures.sharedBudgetEnabled else {
            state = nil
            return
        }
        state = Self.loadCache(from: cacheURL)
        migrateLegacyInvitingWithoutParticipants()
        refreshAccountAndBootstrap()
    }

    // MARK: - Public API

    func refreshAccountAndBootstrap() {
        guard ProductFeatures.sharedBudgetEnabled else { return }
        Task {
            let available = await cloud.accountAvailable()
            if !available {
                mutateState { snap in
                    if snap != nil {
                        snap?.status = .unavailable
                        snap?.lastError = L10n.string("share.status.unavailable")
                    }
                }
                return
            }
            if let name = await cloud.fetchUserDisplayName() {
                userDisplayName = name
            }
            // Do not re-pull a share we already marked disconnected (stale CMShare zone).
            guard let snap = state,
                  snap.status == .active
                    || snap.status == .inviting
                    || snap.status == .ready
                    || snap.status == .error
                    || snap.status == .unavailable
            else { return }
            if snap.role == .participant {
                await cloud.ensureSharedDatabaseSubscription()
            }
            await validateCachedZoneOrSync()
        }
    }

    /// Owner/participant: if the cached `CMShare-*` zone vanished (Dev reset / stop sharing),
    /// clear stale metadata once — never keep retrying against a dead zone.
    private func validateCachedZoneOrSync() async {
        guard let snap = state, let zoneName = snap.zoneName, !zoneName.isEmpty else {
            syncFromCloud()
            return
        }
        if snap.role == .owner {
            if await cloud.privateZoneExists(zoneName) {
                syncFromCloud()
            } else {
                handleStaleShareZone()
            }
            return
        }
        switch await cloud.lookupParticipantZone(zoneName: zoneName) {
        case .found:
            syncFromCloud()
        case .missing:
            handleStaleShareZone()
        case .indeterminate:
            // Network blip: keep cached share; do not fake a zone wipe.
            break
        }
    }

    /// Create a local+CloudKit shared budget root (owner). Does not invite yet.
    func createBudget(name: String, currency: AppCurrency = .byn) async {
        guard ProductFeatures.sharedBudgetEnabled else { return }
        guard !isBusy else { return }
        isBusy = true
        // Let the create button show its spinner before CloudKit work starts.
        await Task.yield()
        defer { isBusy = false }

        let available = await cloud.accountAvailable()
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
        // Participants get readWrite via UICloudSharingController (.allowReadWrite).
        share.publicPermission = .none

        do {
            try await cloud.save(zone: zone)
            // Root + share must land in one CKModifyRecordsOperation; use server-returned
            // CKShare so share.url is populated before UICloudSharingController.
            let saved = try await cloud.save(records: [root, share], database: cloud.privateDatabase)
            let savedShare = saved.compactMap { $0 as? CKShare }.first ?? share
            var readyShare = savedShare
            if readyShare.url == nil {
                readyShare = try await cloud.fetchShare(recordID: share.recordID)
            }
            snap.zoneName = zoneID.zoneName
            snap.rootRecordName = rootID.recordName
            snap.shareRecordName = readyShare.recordID.recordName
            snap.shareURLString = readyShare.url?.absoluteString
            snap.participants = SharedBudgetStatusResolver.participantInfos(from: readyShare)
            snap.inviteOffered = false
            // Ready = budget exists; invite not sent yet (Ivan's false "Приглашение отправлено").
            snap.status = .ready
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

    /// Loads the saved CKShare (with URL), then presents the system controller (no blank sheet).
    func prepareInviteSheet() async {
        guard ProductFeatures.sharedBudgetEnabled else { return }
        guard let snap = state, snap.role == .owner else { return }
        guard !isPresentingShareUI, !CloudSharingPresenter.isPresenting else { return }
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
        await Task.yield()
        let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
        let shareID = CKRecord.ID(recordName: shareName, zoneID: zoneID)
        let rootID = CKRecord.ID(recordName: rootName, zoneID: zoneID)
        do {
            let share = try await cloud.ensureOwnerShareReady(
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
            applyShareSnapshot(share, inviteOffered: snap.inviteOffered)
            isBusy = false
            presentSharingController(share)
        } catch {
            isBusy = false
            applyCloudError(error)
        }
    }

    private func presentSharingController(_ share: CKShare) {
        isPresentingShareUI = true
        showSharingSheet = false
        CloudSharingPresenter.present(
            share: share,
            container: cloudKitContainer,
            onShareUpdated: { [weak self] updated in
                self?.sharingControllerDidUpdate(updated)
            },
            onFailed: { [weak self] error in
                self?.sharingControllerDidFail(error)
            },
            onInviteActivityCompleted: { [weak self] success in
                guard success else { return }
                self?.mutateState { $0?.inviteOffered = true }
            },
            onDismiss: { [weak self] in
                guard let self else { return }
                self.isPresentingShareUI = false
                self.showSharingSheet = false
                // Refresh from CloudKit after the system UI closes - off the hot path of dismiss.
                Task { await self.refreshShareStatusAfterDismiss() }
            }
        )
    }

    /// Lightweight post-dismiss refresh: fetch CKShare only, update status/participants.
    private func refreshShareStatusAfterDismiss() async {
        guard let snap = state, snap.role == .owner,
              let zoneName = snap.zoneName,
              let shareName = snap.shareRecordName
        else { return }
        let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
        let shareID = CKRecord.ID(recordName: shareName, zoneID: zoneID)
        do {
            let share = try await cloud.fetchShare(recordID: shareID)
            pendingShare = share
            applyShareSnapshot(share, inviteOffered: state?.inviteOffered ?? false)
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                handleStaleShareZone()
            }
            // Soft-fail: keep last known status; full sync can retry.
        }
    }

    @discardableResult
    func addTransaction(
        amount: Double,
        type: TransactionType,
        note: String?,
        categoryName: String,
        date: Date = .now,
        accountId: String? = nil
    ) async -> String? {
        guard ProductFeatures.sharedBudgetEnabled else { return nil }
        guard var snap = state,
              snap.status == .active || snap.status == .inviting || snap.status == .ready
        else { return nil }
        guard let zoneName = snap.zoneName else { return nil }
        isBusy = true
        defer { isBusy = false }

        let linkedAccountId: String?
        if let accountId, snap.accounts.contains(where: { $0.id == accountId }) {
            linkedAccountId = accountId
        } else {
            linkedAccountId = nil
        }

        let tx = SharedBudgetTransaction(
            amount: amount,
            type: type,
            note: note,
            date: date,
            categoryName: categoryName,
            createdByDisplay: userDisplayName,
            accountId: linkedAccountId
        )

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return nil }

        let recordID = CKRecord.ID(recordName: "txn-\(tx.id)", zoneID: zoneID)
        let record = CKRecord(recordType: SharedBudgetRecordType.transaction, recordID: recordID)
        applyTransactionFields(tx, budgetId: snap.budgetId, to: record)
        attachToShareRoot(record, snap: snap, zoneID: zoneID)

        let db: CKDatabase = snap.role == .owner ? cloud.privateDatabase : cloud.sharedDatabase
        do {
            try await saveRecordsWithLinkedGoalDegrade([record], database: db)
            var stored = tx
            stored.recordName = recordID.recordName
            snap.transactions.insert(stored, at: 0)
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
            return stored.id
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                handleStaleShareZone()
                return nil
            }
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            return nil
        }
    }

    /// Returns `true` when the CloudKit delete (+ optional goal reverse) succeeded (V3-P0-3).
    @discardableResult
    func deleteTransaction(id: String) async -> Bool {
        guard var snap = state,
              snap.status == .active || snap.status == .inviting || snap.status == .ready
        else { return false }
        guard let zoneName = snap.zoneName else { return false }
        guard let index = snap.transactions.firstIndex(where: { $0.id == id }) else { return false }
        isBusy = true
        defer { isBusy = false }

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return false }
        let tx = snap.transactions[index]
        let recordName = tx.recordName ?? "txn-\(tx.id)"
        let recordID = CKRecord.ID(recordName: recordName, zoneID: zoneID)
        let db: CKDatabase = snap.role == .owner ? cloud.privateDatabase : cloud.sharedDatabase
        do {
            var recordsToSave: [CKRecord] = []
            var reversedGoal: SharedBudgetGoal?
            var reversedGoalIndex: Int?
            // Contribute debit → reverse goal.currentAmount so progress is not orphaned (NEW-P1-3).
            // Atomic with txn delete in one modify (V3-P0-4) — never leave goal reduced while txn lives.
            if let goalId = tx.goalId, !goalId.isEmpty,
               let goalIndex = snap.goals.firstIndex(where: { $0.id == goalId }) {
                let goalRecordName = snap.goals[goalIndex].recordName ?? "goal-\(goalId)"
                let goalRecordID = CKRecord.ID(recordName: goalRecordName, zoneID: zoneID)
                let goalRecord = (try? await cloud.fetchRecord(recordID: goalRecordID, database: db))
                    ?? CKRecord(recordType: SharedBudgetRecordType.goal, recordID: goalRecordID)
                var goal = decodeGoal(from: goalRecord) ?? snap.goals[goalIndex]
                let rounded = (tx.amount * 100).rounded() / 100
                goal.currentAmount = max(0, ((goal.currentAmount - rounded) * 100).rounded() / 100)
                if goal.currentAmount < goal.targetAmount {
                    goal.isCompleted = false
                }
                goal.updatedAt = .now
                applyGoalFields(goal, budgetId: snap.budgetId, to: goalRecord)
                attachToShareRoot(goalRecord, snap: snap, zoneID: zoneID)
                recordsToSave.append(goalRecord)
                reversedGoal = goal
                reversedGoalIndex = goalIndex
            }
            try await cloud.modify(
                recordsToSave: recordsToSave.isEmpty ? nil : recordsToSave,
                recordIDsToDelete: [recordID],
                database: db
            )
            if let reversedGoal, let reversedGoalIndex {
                snap.goals[reversedGoalIndex] = reversedGoal
            }
            snap.transactions.removeAll { $0.id == id }
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
            return true
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                handleStaleShareZone()
                return false
            }
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            return false
        }
    }

    @discardableResult
    func createAccount(
        name: String,
        openingBalance: Double = 0,
        symbolName: String = "banknote"
    ) async -> Bool {
        guard var snap = state,
              snap.status == .active || snap.status == .inviting || snap.status == .ready
        else { return false }
        guard let zoneName = snap.zoneName else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        isBusy = true
        defer { isBusy = false }

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return false }

        var account = SharedBudgetAccount(
            name: trimmed,
            openingBalance: openingBalance,
            currencyRaw: snap.currencyRaw,
            createdByDisplay: userDisplayName,
            symbolName: symbolName
        )
        let recordID = CKRecord.ID(recordName: "acct-\(account.id)", zoneID: zoneID)
        let record = CKRecord(recordType: SharedBudgetRecordType.account, recordID: recordID)
        applyAccountFields(account, budgetId: snap.budgetId, to: record)
        attachToShareRoot(record, snap: snap, zoneID: zoneID)

        let db: CKDatabase = snap.role == .owner ? cloud.privateDatabase : cloud.sharedDatabase
        do {
            try await saveRecordsWithAdditiveFieldDegrade([record], database: db)
            account.recordName = recordID.recordName
            snap.accounts.insert(account, at: 0)
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
            return true
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                handleStaleShareZone()
                return false
            }
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            return false
        }
    }

    @discardableResult
    func updateAccount(_ account: SharedBudgetAccount) async -> Bool {
        guard var snap = state,
              snap.status == .active || snap.status == .inviting || snap.status == .ready
        else { return false }
        guard let zoneName = snap.zoneName else { return false }
        guard let index = snap.accounts.firstIndex(where: { $0.id == account.id }) else { return false }
        let trimmed = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        isBusy = true
        defer { isBusy = false }

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return false }
        var next = account
        next.name = trimmed
        next.symbolName = next.symbolName.isEmpty ? "banknote" : next.symbolName
        next.updatedAt = .now

        let recordName = next.recordName ?? "acct-\(next.id)"
        let recordID = CKRecord.ID(recordName: recordName, zoneID: zoneID)
        let db: CKDatabase = snap.role == .owner ? cloud.privateDatabase : cloud.sharedDatabase
        do {
            let record = (try? await cloud.fetchRecord(recordID: recordID, database: db))
                ?? CKRecord(recordType: SharedBudgetRecordType.account, recordID: recordID)
            applyAccountFields(next, budgetId: snap.budgetId, to: record)
            attachToShareRoot(record, snap: snap, zoneID: zoneID)
            try await saveRecordsWithAdditiveFieldDegrade([record], database: db)
            next.recordName = recordID.recordName
            snap.accounts[index] = next
            snap.accounts.sort { $0.updatedAt > $1.updatedAt }
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
            return true
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                handleStaleShareZone()
                return false
            }
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            return false
        }
    }

    /// Delete shared wallet without jumping budget Σ: clear txn links + fold opening first, then delete.
    /// Fold + account delete are one CloudKit modify so a fail cannot leave Σ double-counted (V4-P1-FOLD).
    @discardableResult
    func deleteAccount(id: String) async -> Bool {
        guard var snap = state,
              snap.status == .active || snap.status == .inviting || snap.status == .ready
        else { return false }
        guard let zoneName = snap.zoneName else { return false }
        guard let index = snap.accounts.firstIndex(where: { $0.id == id }) else { return false }
        isBusy = true
        defer { isBusy = false }

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return false }
        let account = snap.accounts[index]
        let recordName = account.recordName ?? "acct-\(account.id)"
        let recordID = CKRecord.ID(recordName: recordName, zoneID: zoneID)
        let db: CKDatabase = snap.role == .owner ? cloud.privateDatabase : cloud.sharedDatabase
        let opening = (account.openingBalance * 100).rounded() / 100
        do {
            // 1) Clear accountId on linked txns first (abort delete if any fetch/save fails — V3-P1-2).
            let linkedIndices = snap.transactions.indices.filter { snap.transactions[$0].accountId == id }
            var clearedRecords: [CKRecord] = []
            clearedRecords.reserveCapacity(linkedIndices.count)
            for i in linkedIndices {
                snap.transactions[i].accountId = nil
                let tx = snap.transactions[i]
                let txName = tx.recordName ?? "txn-\(tx.id)"
                let txID = CKRecord.ID(recordName: txName, zoneID: zoneID)
                let record = try await cloud.fetchRecord(recordID: txID, database: db)
                applyTransactionFields(tx, budgetId: snap.budgetId, to: record)
                attachToShareRoot(record, snap: snap, zoneID: zoneID)
                clearedRecords.append(record)
            }
            if !clearedRecords.isEmpty {
                try await saveRecordsWithAdditiveFieldDegrade(clearedRecords, database: db)
            }

            // 2+3) Fold opening + delete account in one modify (V4-P1-FOLD).
            var foldRecord: CKRecord?
            var foldTx: SharedBudgetTransaction?
            if abs(opening) >= 0.005 {
                let foldType: TransactionType = opening >= 0 ? .income : .expense
                let fold = SharedBudgetTransaction(
                    amount: abs(opening),
                    type: foldType,
                    note: account.name,
                    categoryName: L10n.string("share.account.openingFold"),
                    createdByDisplay: userDisplayName,
                    accountId: nil
                )
                let foldID = CKRecord.ID(recordName: "txn-\(fold.id)", zoneID: zoneID)
                let record = CKRecord(recordType: SharedBudgetRecordType.transaction, recordID: foldID)
                applyTransactionFields(fold, budgetId: snap.budgetId, to: record)
                attachToShareRoot(record, snap: snap, zoneID: zoneID)
                foldRecord = record
                foldTx = fold
            }
            let recordsToSave: [CKRecord]? = foldRecord.map { [$0] }
            try await cloud.modify(
                recordsToSave: recordsToSave,
                recordIDsToDelete: [recordID],
                database: db
            )
            if let foldRecord, var stored = foldTx {
                stored.recordName = foldRecord.recordID.recordName
                snap.transactions.insert(stored, at: 0)
            }
            snap.accounts.removeAll { $0.id == id }
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
            return true
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                handleStaleShareZone()
                return false
            }
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            return false
        }
    }

    @discardableResult
    func createGoal(name: String, targetAmount: Double, note: String? = nil) async -> Bool {
        guard var snap = state,
              snap.status == .active || snap.status == .inviting || snap.status == .ready
        else { return false }
        guard let zoneName = snap.zoneName else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, targetAmount > 0 else { return false }
        isBusy = true
        defer { isBusy = false }

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return false }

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
        attachToShareRoot(record, snap: snap, zoneID: zoneID)

        let db: CKDatabase = snap.role == .owner ? cloud.privateDatabase : cloud.sharedDatabase
        do {
            try await cloud.save(records: [record], database: db)
            goal.recordName = recordID.recordName
            snap.goals.insert(goal, at: 0)
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
            return true
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                handleStaleShareZone()
                return false
            }
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            return false
        }
    }

    /// Contribute to a shared goal **and** debit a shared wallet via `CMSharedTxn` in one CloudKit batch.
    /// Without a wallet debit, progress was a phantom memo — personal/shared balances stayed unchanged.
    /// Returns the saved expense transaction id for Undo (V4-P2-1).
    @discardableResult
    func contribute(toGoalId goalId: String, amount: Double, accountId: String? = nil) async -> String? {
        guard amount > 0 else { return nil }
        guard var snap = state,
              snap.status == .active || snap.status == .inviting || snap.status == .ready
        else { return nil }
        guard let zoneName = snap.zoneName else { return nil }
        guard let index = snap.goals.firstIndex(where: { $0.id == goalId }) else { return nil }
        isBusy = true
        defer { isBusy = false }

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return nil }
        let recordName = snap.goals[index].recordName ?? "goal-\(goalId)"
        let recordID = CKRecord.ID(recordName: recordName, zoneID: zoneID)
        let db: CKDatabase = snap.role == .owner ? cloud.privateDatabase : cloud.sharedDatabase
        let rounded = (amount * 100).rounded() / 100
        let linkedAccountId: String? = {
            if let accountId, snap.accounts.contains(where: { $0.id == accountId }) {
                return accountId
            }
            return snap.accounts.first?.id
        }()
        let goalName = snap.goals[index].name

        // Re-fetch + retry so concurrent contributes do not last-write-wins away money.
        var lastError: Error?
        for _ in 0..<3 {
            do {
                let record = (try? await cloud.fetchRecord(recordID: recordID, database: db))
                    ?? CKRecord(recordType: SharedBudgetRecordType.goal, recordID: recordID)
                var goal = decodeGoal(from: record) ?? snap.goals[index]
                goal.currentAmount = ((goal.currentAmount + rounded) * 100).rounded() / 100
                goal.updatedAt = .now
                if goal.currentAmount >= goal.targetAmount {
                    goal.isCompleted = true
                }
                applyGoalFields(goal, budgetId: snap.budgetId, to: record)
                attachToShareRoot(record, snap: snap, zoneID: zoneID)

                let tx = SharedBudgetTransaction(
                    amount: rounded,
                    type: .expense,
                    note: goalName,
                    categoryName: L10n.string("share.goal.section"),
                    createdByDisplay: userDisplayName,
                    accountId: linkedAccountId,
                    goalId: goalId
                )
                let txRecordID = CKRecord.ID(recordName: "txn-\(tx.id)", zoneID: zoneID)
                let txRecord = CKRecord(recordType: SharedBudgetRecordType.transaction, recordID: txRecordID)
                applyTransactionFields(tx, budgetId: snap.budgetId, to: txRecord)
                attachToShareRoot(txRecord, snap: snap, zoneID: zoneID)

                // Goal + txn in one save; degrade linkedGoalId if Production schema lacks the field.
                try await saveRecordsWithAdditiveFieldDegrade([record, txRecord], database: db)
                goal.recordName = recordID.recordName
                var stored = tx
                stored.recordName = txRecordID.recordName
                if let liveIndex = snap.goals.firstIndex(where: { $0.id == goalId }) {
                    snap.goals[liveIndex] = goal
                } else {
                    snap.goals.insert(goal, at: 0)
                }
                snap.goals.sort { $0.updatedAt > $1.updatedAt }
                snap.transactions.insert(stored, at: 0)
                snap.updatedAt = .now
                snap.lastError = nil
                state = snap
                persist()
                return stored.id
            } catch {
                lastError = error
                if SharedCloudKitError.isMissingZone(error) {
                    handleStaleShareZone()
                    return nil
                }
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }
        if let lastError {
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: lastError)
            }
        }
        return nil
    }

    @discardableResult
    func deleteGoal(id: String) async -> Bool {
        guard var snap = state,
              snap.status == .active || snap.status == .inviting || snap.status == .ready
        else { return false }
        guard let zoneName = snap.zoneName else { return false }
        guard let index = snap.goals.firstIndex(where: { $0.id == id }) else { return false }
        isBusy = true
        defer { isBusy = false }

        guard let zoneID = await resolveZoneID(for: snap, zoneName: zoneName) else { return false }
        let goal = snap.goals[index]
        let recordName = goal.recordName ?? "goal-\(goal.id)"
        let recordID = CKRecord.ID(recordName: recordName, zoneID: zoneID)
        let db: CKDatabase = snap.role == .owner ? cloud.privateDatabase : cloud.sharedDatabase
        do {
            try await cloud.delete(recordIDs: [recordID], database: db)
            snap.goals.remove(at: index)
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()
            return true
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                handleStaleShareZone()
                return false
            }
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            return false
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
        let db: CKDatabase = snap.role == .owner ? cloud.privateDatabase : cloud.sharedDatabase
        do {
            let record = (try? await cloud.fetchRecord(recordID: recordID, database: db))
                ?? CKRecord(recordType: SharedBudgetRecordType.goal, recordID: recordID)
            applyGoalFields(goal, budgetId: snap.budgetId, to: record)
            attachToShareRoot(record, snap: snap, zoneID: zoneID)
            try await cloud.save(records: [record], database: db)
            snap.goals[index] = goal
            snap.updatedAt = .now
            state = snap
            persist()
        } catch {
            if SharedCloudKitError.isMissingZone(error) {
                handleStaleShareZone()
                return
            }
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
        }
    }

    func syncFromCloud() {
        guard ProductFeatures.sharedBudgetEnabled else { return }
        Task { await pullFromCloud() }
    }

    func acceptShare(metadata: CKShare.Metadata, source: String = "unknown") {
        guard ProductFeatures.sharedBudgetEnabled else { return }
        Task { await acceptShareAsync(metadata: metadata, source: source) }
    }

    /// Stops owner share / leaves as participant. `false` = server leave failed (do not wipe as success).
    /// Runs even when the feature is hidden, so Delete all data can still leave a CKShare.
    @discardableResult
    func leaveOrStopSharing() async -> Bool {
        let snap = state ?? Self.loadCache(from: cacheURL)
        guard let snap else { return true }
        isBusy = true
        await Task.yield()
        defer { isBusy = false }

        if snap.role == .owner {
            return await stopSharingAsOwner(snap)
        }
        return await leaveAsParticipant(snap)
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
        SharedCloudKitError.logCloudKit(CKError(.zoneNotFound))
        mutateState { snap in
            guard snap != nil else { return }
            snap?.status = .disconnected
            snap?.zoneName = nil
            snap?.rootRecordName = nil
            snap?.shareRecordName = nil
            snap?.shareURLString = nil
            snap?.transactions = []
            snap?.goals = []
            snap?.accounts = []
            snap?.participants = []
            snap?.inviteOffered = false
            snap?.lastError = L10n.string("share.error.missingZone")
            snap?.updatedAt = .now
        }
        pendingShare = nil
        persist()
        NotificationCenter.default.post(name: .checkMoneySharedBudgetDidReset, object: nil)
    }

    func sharingControllerDidUpdate(_ share: CKShare?) {
        guard ProductFeatures.sharedBudgetEnabled else { return }
        guard let share else {
            // Stop Sharing from the system UI.
            Task { await leaveOrStopSharing() }
            return
        }
        pendingShare = share
        applyShareSnapshot(share, inviteOffered: state?.inviteOffered ?? false)
    }

    func sharingControllerDidFail(_ error: Error) {
        guard ProductFeatures.sharedBudgetEnabled else { return }
        applyCloudError(error)
    }

    // MARK: - Accept / leave

    private func acceptShareAsync(metadata: CKShare.Metadata, source: String) async {
        let shareKey = metadata.share.recordID.recordName
        if acceptingShareRecordNames.contains(shareKey) {
            lastAcceptDiagnostic = "\(source): skipped duplicate accept for \(shareKey)"
            return
        }
        // Already joined this share as participant — refresh instead of re-accept.
        if let snap = state,
           snap.role == .participant,
           snap.shareRecordName == shareKey,
           snap.status == .active || snap.status == .error
        {
            lastAcceptDiagnostic = "\(source): already joined \(shareKey); refreshing"
            await cloud.ensureSharedDatabaseSubscription()
            await pullFromCloud()
            return
        }

        // One shared budget slot per device: do not clobber an existing owner budget.
        if let snap = state,
           snap.role == .owner,
           snap.canMutateLedger || snap.status == .error,
           let existingShare = snap.shareRecordName,
           !existingShare.isEmpty,
           existingShare != shareKey
        {
            lastAcceptDiagnostic = "\(source): blocked accept \(shareKey); owner already has \(existingShare)"
            mutateState {
                $0?.status = .error
                $0?.lastError = L10n.string("share.error.alreadyOwner")
            }
            return
        }

        acceptingShareRecordNames.insert(shareKey)
        isBusy = true
        lastAcceptDiagnostic = "\(source): accepting \(shareKey)…"
        defer {
            acceptingShareRecordNames.remove(shareKey)
            isBusy = false
        }

        // Show in-progress on the Shared Budget screen (not silent idle).
        mutateState {
            if $0 == nil {
                var snap = SharedBudgetState.empty(name: L10n.string("share.defaultName"), currency: .byn)
                snap.role = .participant
                snap.status = .inviting
                snap.lastError = nil
                $0 = snap
            } else if $0?.role != .owner {
                $0?.role = .participant
                $0?.status = .inviting
                $0?.lastError = nil
            }
        }

        do {
            // Hierarchical shares (CKShare(rootRecord:)) expose the budget root here.
            guard let root = metadata.hierarchicalRootRecordID else {
                throw NSError(
                    domain: "SharedBudget",
                    code: 422,
                    userInfo: [NSLocalizedDescriptionKey: L10n.string("share.error.acceptMissingRoot")]
                )
            }

            try await cloud.accept(metadata)
            await cloud.ensureSharedDatabaseSubscription()

            let share = metadata.share
            var snap = SharedBudgetState.empty(
                name: (share[CKShare.SystemFieldKey.title] as? String) ?? L10n.string("share.defaultName"),
                currency: .byn
            )
            snap.budgetId = root.recordName.replacingOccurrences(of: "budget-", with: "")
            snap.role = .participant
            snap.status = .active
            snap.zoneName = root.zoneID.zoneName
            snap.rootRecordName = root.recordName
            snap.shareRecordName = share.recordID.recordName
            snap.shareURLString = share.url?.absoluteString
            snap.participants = SharedBudgetStatusResolver.participantInfos(from: share)
            snap.ownerDisplayName = metadata.ownerIdentity.nameComponents.flatMap {
                PersonNameComponentsFormatter.localizedString(from: $0, style: .default)
            }
            snap.lastError = nil
            state = snap
            persist()
            lastAcceptDiagnostic = "\(source): accepted \(shareKey) as participant"
            await pullFromCloud()
        } catch {
            let reason = SharedCloudKitError.userMessage(for: error)
            let detail = String(format: L10n.string("share.error.acceptFailed"), reason)
            lastAcceptDiagnostic = "\(source): failed \(shareKey): \(reason)"
            mutateState {
                if $0 == nil {
                    var snap = SharedBudgetState.empty(name: L10n.string("share.defaultName"), currency: .byn)
                    snap.role = .participant
                    snap.status = .error
                    snap.lastError = detail
                    $0 = snap
                } else {
                    $0?.role = .participant
                    $0?.status = .error
                    $0?.lastError = detail
                }
            }
            persist()
        }
    }

    private func stopSharingAsOwner(_ snap: SharedBudgetState) async -> Bool {
        guard let zoneName = snap.zoneName, let shareName = snap.shareRecordName else {
            markDisconnected()
            return true
        }
        let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
        let shareID = CKRecord.ID(recordName: shareName, zoneID: zoneID)
        do {
            let share = try await cloud.fetchShare(recordID: shareID)
            share.publicPermission = .none
            for participant in share.participants where participant.role != .owner {
                share.removeParticipant(participant)
            }
            try await cloud.save(records: [share], database: cloud.privateDatabase)
            try await cloud.deleteZone(zoneID)
            markDisconnected()
            return true
        } catch {
            // Keep .error — do not fake disconnected when zone/share may still exist (V3-P1-6).
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            persist()
            return false
        }
    }

    private func leaveAsParticipant(_ snap: SharedBudgetState) async -> Bool {
        guard let zoneName = snap.zoneName, let shareName = snap.shareRecordName else {
            markDisconnected()
            return true
        }
        do {
            let zoneID = await cloud.resolveParticipantZoneID(zoneName: zoneName)
                ?? CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
            let shareID = CKRecord.ID(recordName: shareName, zoneID: zoneID)
            let share = try await cloud.fetchShare(recordID: shareID, database: cloud.sharedDatabase)
            if let me = share.currentUserParticipant {
                share.removeParticipant(me)
                try await cloud.save(records: [share], database: cloud.sharedDatabase)
            }
            markDisconnected()
            return true
        } catch {
            mutateState {
                $0?.status = .error
                $0?.lastError = SharedCloudKitError.userMessage(for: error)
            }
            persist()
            return false
        }
    }

    private func markDisconnected() {
        mutateState {
            $0?.status = .disconnected
            $0?.shareURLString = nil
            $0?.transactions = []
            $0?.goals = []
            $0?.accounts = []
            $0?.participants = []
            $0?.inviteOffered = false
            $0?.updatedAt = .now
        }
        pendingShare = nil
        persist()
        NotificationCenter.default.post(name: .checkMoneySharedBudgetDidReset, object: nil)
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
                db = cloud.privateDatabase
            } else {
                switch await cloud.lookupParticipantZone(zoneName: zoneName) {
                case .found(let resolved):
                    zoneID = resolved
                case .missing:
                    handleStaleShareZone()
                    return
                case .indeterminate:
                    mutateState {
                        $0?.lastError = L10n.string("share.error.network")
                    }
                    return
                }
                db = cloud.sharedDatabase
            }

            if let rootName = snap.rootRecordName {
                let rootID = CKRecord.ID(recordName: rootName, zoneID: zoneID)
                if let root = try? await cloud.fetchRecord(recordID: rootID, database: db) {
                    if let name = root[SharedBudgetField.name] as? String { snap.name = name }
                    if let currency = root[SharedBudgetField.currencyRaw] as? String {
                        snap.currencyRaw = currency
                    }
                }
            }

            if let shareName = snap.shareRecordName {
                let shareID = CKRecord.ID(recordName: shareName, zoneID: zoneID)
                if let share = try? await cloud.fetchShare(recordID: shareID, database: db) {
                    pendingShare = share
                    snap.shareURLString = share.url?.absoluteString
                    snap.participants = SharedBudgetStatusResolver.participantInfos(from: share)
                    if snap.role == .owner {
                        snap.status = SharedBudgetStatusResolver.ownerStatus(
                            from: share,
                            inviteOffered: snap.inviteOffered
                        )
                    } else {
                        snap.status = .active
                    }
                }
            }

            let records = try await cloud.fetchAllRecords(in: zoneID, database: db)
            var txs: [SharedBudgetTransaction] = []
            var goals: [SharedBudgetGoal] = []
            var accounts: [SharedBudgetAccount] = []
            var orphansNeedingParent: [CKRecord] = []
            for record in records {
                switch record.recordType {
                case SharedBudgetRecordType.transaction:
                    if let tx = decodeTransaction(from: record) {
                        txs.append(tx)
                    }
                    if record.parent == nil {
                        orphansNeedingParent.append(record)
                    }
                case SharedBudgetRecordType.goal:
                    if let goal = decodeGoal(from: record) {
                        goals.append(goal)
                    }
                    if record.parent == nil {
                        orphansNeedingParent.append(record)
                    }
                case SharedBudgetRecordType.account:
                    if let account = decodeAccount(from: record) {
                        accounts.append(account)
                    }
                    if record.parent == nil {
                        orphansNeedingParent.append(record)
                    }
                default:
                    continue
                }
            }
            snap.transactions = txs.sorted { $0.date > $1.date }
            snap.goals = goals.sorted { $0.updatedAt > $1.updatedAt }
            snap.accounts = accounts.sorted { $0.updatedAt > $1.updatedAt }
            snap.updatedAt = .now
            snap.lastError = nil
            state = snap
            persist()

            // Owner-only: attach missing hierarchical parents so participants see old rows.
            if snap.role == .owner, !orphansNeedingParent.isEmpty, snap.rootRecordName != nil {
                for record in orphansNeedingParent {
                    attachToShareRoot(record, snap: snap, zoneID: zoneID)
                }
                try? await cloud.save(records: orphansNeedingParent, database: db)
            }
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
            if await cloud.privateZoneExists(zoneName) {
                return zoneID
            }
            handleStaleShareZone()
            return nil
        }
        switch await cloud.lookupParticipantZone(zoneName: zoneName) {
        case .found(let resolved):
            return resolved
        case .missing:
            handleStaleShareZone()
            return nil
        case .indeterminate:
            mutateState {
                $0?.lastError = L10n.string("share.error.network")
            }
            return nil
        }
    }

    /// Hierarchical CKShare only exposes descendants of the root. Without `parent`,
    /// child records stay owner-private and vanish for participants / after some pulls.
    private func attachToShareRoot(_ record: CKRecord, snap: SharedBudgetState, zoneID: CKRecordZone.ID) {
        guard let rootName = snap.rootRecordName, !rootName.isEmpty else { return }
        let rootID = CKRecord.ID(recordName: rootName, zoneID: zoneID)
        if record.parent?.recordID == rootID { return }
        record.setParent(rootID)
    }

    private func applyTransactionFields(_ tx: SharedBudgetTransaction, budgetId: String, to record: CKRecord) {
        record[SharedBudgetField.transactionId] = tx.id as CKRecordValue
        record[SharedBudgetField.budgetId] = budgetId as CKRecordValue
        record[SharedBudgetField.amount] = tx.amount as CKRecordValue
        record[SharedBudgetField.typeRaw] = tx.typeRaw as CKRecordValue
        if let note = tx.note, !note.isEmpty {
            record[SharedBudgetField.note] = note as CKRecordValue
        }
        record[SharedBudgetField.date] = tx.date as CKRecordValue
        record[SharedBudgetField.categoryName] = tx.categoryName as CKRecordValue
        record[SharedBudgetField.createdByDisplay] = tx.createdByDisplay as CKRecordValue
        if let accountId = tx.accountId, !accountId.isEmpty {
            record[SharedBudgetField.accountId] = accountId as CKRecordValue
        } else {
            record[SharedBudgetField.accountId] = nil
        }
        // Omit nil / unsupported field so Production without Deploy does not reject every txn save (V3-P0-1).
        if linkedGoalIdSupported, let goalId = tx.goalId, !goalId.isEmpty {
            record[SharedBudgetField.linkedGoalId] = goalId as CKRecordValue
        }
    }

    /// Save records; on unknown-field strip additive keys by rebuild (omit, not nil) and retry once (V4-P1-STRIP).
    /// Sticky latch only after a successful strip-retry (V4-P1-UNKNOWN).
    private func saveRecordsWithAdditiveFieldDegrade(
        _ records: [CKRecord],
        database: CKDatabase
    ) async throws {
        do {
            try await cloud.save(records: records, database: database)
            if recordsContainField(records, SharedBudgetField.linkedGoalId) {
                clearLinkedGoalIdUnsupported()
            }
            if recordsContainField(records, SharedBudgetField.symbolName) {
                clearSymbolNameUnsupported()
            }
        } catch {
            let hadLinked = linkedGoalIdSupported && recordsContainField(records, SharedBudgetField.linkedGoalId)
            let hadSymbol = symbolNameSupported && recordsContainField(records, SharedBudgetField.symbolName)
            guard (hadLinked || hadSymbol), SharedCloudKitError.isUnknownField(error) else { throw error }
            let stripped = recordsOmittingAdditiveFields(
                records,
                omitLinkedGoalId: hadLinked,
                omitSymbolName: hadSymbol
            )
            try await cloud.save(records: stripped, database: database)
            if hadLinked { markLinkedGoalIdUnsupported() }
            if hadSymbol { markSymbolNameUnsupported() }
        }
    }

    /// Backward-compatible name used by older call sites / selftests.
    private func saveRecordsWithLinkedGoalDegrade(
        _ records: [CKRecord],
        database: CKDatabase
    ) async throws {
        try await saveRecordsWithAdditiveFieldDegrade(records, database: database)
    }

    private func recordsContainField(_ records: [CKRecord], _ field: String) -> Bool {
        records.contains { $0[field] != nil }
    }

    /// Rebuild records without additive keys so `.allKeys` does not re-send unknown fields as nil (V4-P1-STRIP).
    private func recordsOmittingAdditiveFields(
        _ records: [CKRecord],
        omitLinkedGoalId: Bool,
        omitSymbolName: Bool
    ) -> [CKRecord] {
        records.map { original in
            let dropLinked = omitLinkedGoalId
                && original.recordType == SharedBudgetRecordType.transaction
                && original[SharedBudgetField.linkedGoalId] != nil
            let dropSymbol = omitSymbolName
                && original.recordType == SharedBudgetRecordType.account
                && original[SharedBudgetField.symbolName] != nil
            guard dropLinked || dropSymbol else { return original }
            let copy = CKRecord(recordType: original.recordType, recordID: original.recordID)
            for key in original.allKeys() {
                if dropLinked, key == SharedBudgetField.linkedGoalId { continue }
                if dropSymbol, key == SharedBudgetField.symbolName { continue }
                copy[key] = original[key]
            }
            if let parent = original.parent {
                copy.setParent(parent.recordID)
            }
            return copy
        }
    }

    private func applyAccountFields(_ account: SharedBudgetAccount, budgetId: String, to record: CKRecord) {
        record[SharedBudgetField.accountId] = account.id as CKRecordValue
        record[SharedBudgetField.budgetId] = budgetId as CKRecordValue
        record[SharedBudgetField.name] = account.name as CKRecordValue
        record[SharedBudgetField.openingBalance] = account.openingBalance as CKRecordValue
        record[SharedBudgetField.currencyRaw] = account.currencyRaw as CKRecordValue
        record[SharedBudgetField.createdByDisplay] = account.createdByDisplay as CKRecordValue
        record[SharedBudgetField.createdAt] = account.createdAt as CKRecordValue
        record[SharedBudgetField.updatedAt] = account.updatedAt as CKRecordValue
        // Omit empty / unsupported so Production without Deploy does not reject account save (V4-P0-OPS-3).
        if symbolNameSupported {
            let symbol = account.symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !symbol.isEmpty {
                record[SharedBudgetField.symbolName] = symbol as CKRecordValue
            }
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

    private func decodeTransaction(from record: CKRecord) -> SharedBudgetTransaction? {
        guard let id = SharedBudgetCKValue.string(record, SharedBudgetField.transactionId),
              let amount = SharedBudgetCKValue.double(record, SharedBudgetField.amount),
              let typeRaw = SharedBudgetCKValue.string(record, SharedBudgetField.typeRaw)
        else { return nil }
        let accountId = SharedBudgetCKValue.string(record, SharedBudgetField.accountId)
        let linkedGoal = SharedBudgetCKValue.string(record, SharedBudgetField.linkedGoalId)
        return SharedBudgetTransaction(
            id: id,
            amount: amount,
            type: TransactionType(rawValue: typeRaw) ?? .expense,
            note: SharedBudgetCKValue.string(record, SharedBudgetField.note),
            date: SharedBudgetCKValue.date(record, SharedBudgetField.date) ?? .now,
            categoryName: SharedBudgetCKValue.string(record, SharedBudgetField.categoryName) ?? "",
            createdByDisplay: SharedBudgetCKValue.string(record, SharedBudgetField.createdByDisplay) ?? "",
            recordName: record.recordID.recordName,
            accountId: (accountId?.isEmpty == false) ? accountId : nil,
            goalId: (linkedGoal?.isEmpty == false) ? linkedGoal : nil
        )
    }

    private func decodeAccount(from record: CKRecord) -> SharedBudgetAccount? {
        guard let id = SharedBudgetCKValue.string(record, SharedBudgetField.accountId),
              let name = SharedBudgetCKValue.string(record, SharedBudgetField.name)
        else { return nil }
        return SharedBudgetAccount(
            id: id,
            name: name,
            openingBalance: SharedBudgetCKValue.double(record, SharedBudgetField.openingBalance) ?? 0,
            currencyRaw: SharedBudgetCKValue.string(record, SharedBudgetField.currencyRaw)
                ?? AppCurrency.byn.rawValue,
            createdByDisplay: SharedBudgetCKValue.string(record, SharedBudgetField.createdByDisplay) ?? "",
            createdAt: SharedBudgetCKValue.date(record, SharedBudgetField.createdAt) ?? .now,
            updatedAt: SharedBudgetCKValue.date(record, SharedBudgetField.updatedAt) ?? .now,
            recordName: record.recordID.recordName,
            symbolName: SharedBudgetCKValue.string(record, SharedBudgetField.symbolName) ?? "banknote"
        )
    }

    private func decodeGoal(from record: CKRecord) -> SharedBudgetGoal? {
        guard let id = SharedBudgetCKValue.string(record, SharedBudgetField.goalId),
              let name = SharedBudgetCKValue.string(record, SharedBudgetField.name),
              let target = SharedBudgetCKValue.double(record, SharedBudgetField.targetAmount)
        else { return nil }
        let current = SharedBudgetCKValue.double(record, SharedBudgetField.currentAmount) ?? 0
        let isCompleted = SharedBudgetCKValue.bool(record, SharedBudgetField.isCompleted)
            ?? (current >= target && target > 0)
        return SharedBudgetGoal(
            id: id,
            name: name,
            targetAmount: target,
            currentAmount: current,
            note: SharedBudgetCKValue.string(record, SharedBudgetField.note),
            createdByDisplay: SharedBudgetCKValue.string(record, SharedBudgetField.createdByDisplay) ?? "",
            isCompleted: isCompleted,
            createdAt: SharedBudgetCKValue.date(record, SharedBudgetField.createdAt) ?? .now,
            updatedAt: SharedBudgetCKValue.date(record, SharedBudgetField.updatedAt) ?? .now,
            recordName: record.recordID.recordName
        )
    }

    private func applyShareSnapshot(_ share: CKShare, inviteOffered: Bool) {
        mutateState { snap in
            guard var current = snap else { return }
            current.shareURLString = share.url?.absoluteString
            current.shareRecordName = share.recordID.recordName
            current.participants = SharedBudgetStatusResolver.participantInfos(from: share)
            current.inviteOffered = inviteOffered
            if current.role == .owner {
                // Never keep inviting without real pending/accepted invitees or offered flag.
                current.status = SharedBudgetStatusResolver.ownerStatus(
                    from: share,
                    inviteOffered: inviteOffered
                )
                current.lastError = nil
            }
            current.updatedAt = .now
            snap = current
        }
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

    /// Older builds set `.inviting` as soon as a CKShare existed. Downgrade when nobody is pending.
    private func migrateLegacyInvitingWithoutParticipants() {
        guard var snap = state, snap.role == .owner, snap.status == .inviting else { return }
        let hasInvitee = snap.participants.contains {
            !$0.isOwner && ($0.acceptanceRaw == "pending" || $0.acceptanceRaw == "accepted")
        }
        if !hasInvitee && !snap.inviteOffered {
            snap.status = .ready
            state = snap
            persist()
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
