import Foundation
import Combine
import CloudKit
import CoreData

/// Live iCloud / CloudKit sync status for Settings (no extra account system).
///
/// Not `@MainActor`: `DataStore.makeContainer()` and App Intents call in from
/// nonisolated contexts. Backing state is lock-protected; `@Published` mirrors
/// hop to the main queue for SwiftUI.
final class CloudKitSyncMonitor: ObservableObject {
    static let shared = CloudKitSyncMonitor()

    /// Posted when seed may run: first CloudKit import finished, wait timed out, or iCloud unavailable.
    static let cloudStoreSettledNotification = Notification.Name("checkmoney.cloudStoreSettled")

    enum ContainerMode: String {
        case cloudKit
        case localFallback
        case unknown
    }

    private static let lastSyncKey = "icloud.sync.lastSuccess"
    private static let completedImportKey = "icloud.sync.completedImportOnce"
    /// How long a second device waits for CloudKit import before seeding a local cash account.
    /// iOS-on-Mac gets a longer window: silent push / background import is weaker there.
    private static var seedWaitNanoseconds: UInt64 {
        #if os(iOS)
        if ProcessInfo.processInfo.isiOSAppOnMac { return 45_000_000_000 }
        #endif
        return 20_000_000_000
    }

    private struct Snapshot: Equatable {
        var containerMode: ContainerMode = .unknown
        var accountStatus: CKAccountStatus = .couldNotDetermine
        var lastSyncAt: Date?
        var lastEventError: String?
        var openErrorDescription: String?
        var isImportingOrExporting = false
        var hasCompletedImportOnce = false
        var seedWaitTimedOut = false
        var isImporting = false
    }

    private let lock = NSLock()
    private var snapshot = Snapshot()
    private var didStart = false
    private var seedWaitStarted = false

    @Published private(set) var containerMode: ContainerMode = .unknown
    @Published private(set) var accountStatus: CKAccountStatus = .couldNotDetermine
    @Published private(set) var lastSyncAt: Date?
    @Published private(set) var lastEventError: String?
    @Published private(set) var openErrorDescription: String?
    @Published private(set) var isImportingOrExporting = false
    @Published private(set) var hasCompletedImportOnce = false
    @Published private(set) var seedWaitTimedOut = false
    @Published private(set) var isImporting = false

    private init() {
        // All stored properties already have defaults; only seed lastSync under the lock
        // (avoid instance helpers that hop to main while `shared` is still constructing).
        let completedImport = UserDefaults.standard.bool(forKey: Self.completedImportKey)
        if let ts = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? TimeInterval, ts > 0 {
            let date = Date(timeIntervalSince1970: ts)
            lock.lock()
            snapshot.lastSyncAt = date
            snapshot.hasCompletedImportOnce = completedImport
            lock.unlock()
            lastSyncAt = date
            hasCompletedImportOnce = completedImport
        } else if completedImport {
            lock.lock()
            snapshot.hasCompletedImportOnce = true
            lock.unlock()
            hasCompletedImportOnce = true
        }
    }

    func noteContainerMode(_ mode: ContainerMode, openErrorDescription: String? = nil) {
        // Never demote CloudKit → localFallback (Shortcuts / App Intents must not
        // flip Settings to "on this device only" or write a ghost local store).
        var applied = false
        mutateSnapshot { snap in
            if snap.containerMode == .cloudKit, mode == .localFallback {
                return
            }
            snap.containerMode = mode
            snap.openErrorDescription = openErrorDescription
            if mode == .localFallback {
                snap.seedWaitTimedOut = true
            }
            applied = true
        }
        guard applied else { return }
        startIfNeeded()
        refreshAccountStatus()
        if mode == .cloudKit {
            startSeedWaitIfNeeded()
        } else if mode == .localFallback {
            postSettled()
        }
    }

    func startIfNeeded() {
        lock.lock()
        let already = didStart
        if !already { didStart = true }
        lock.unlock()
        guard !already else { return }

        NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            self?.handleCloudKitEvent(note)
        }

        NotificationCenter.default.addObserver(
            forName: Notification.Name.CKAccountChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshAccountStatus()
            // Stale CMShare caches must re-validate after iCloud account flips.
            Task { @MainActor in
                SharedBudgetService.shared.refreshAccountAndBootstrap()
            }
        }

        refreshAccountStatus()
    }

    func refreshAccountStatus() {
        let container = CKContainer(identifier: DataStore.cloudKitContainerID)
        container.accountStatus { [weak self] status, error in
            guard let self else { return }
            var shouldSettle = false
            self.mutateSnapshot { snap in
                snap.accountStatus = status
                if let error {
                    snap.lastEventError = error.localizedDescription
                }
                if status == .noAccount || status == .restricted {
                    snap.seedWaitTimedOut = true
                    shouldSettle = true
                }
            }
            if shouldSettle {
                self.postSettled()
            }
        }
    }

    /// Compact multi-line summary (legacy / accessibility). Prefer `modeTitle` + `lastSyncLine` in Settings.
    var statusSummary: String {
        let snap = currentSnapshot()
        return Self.makeStatusSummary(from: snap)
    }

    /// Last successful sync line only (no “sync: on/off” duplicate of the status row).
    /// Prefer an honest waiting/importing line over a last-export timestamp on a fresh device.
    var lastSyncLine: String {
        let snap = currentSnapshot()
        // A routine import on a synced device keeps its timestamp; swapping lines would reflow Settings.
        if Self.isWaitingForInitialImport(snap) || (snap.isImporting && snap.lastSyncAt == nil) {
            return L10n.string("icloud.status.waitingFirst")
        }
        if let lastSyncAt = snap.lastSyncAt {
            return String(
                format: L10n.string("icloud.status.lastSynced"),
                Self.formatSyncDate(lastSyncAt)
            )
        }
        if snap.accountStatus == .available, snap.containerMode == .cloudKit {
            return L10n.string("icloud.status.waitingFirst")
        }
        return ""
    }

    var unavailableReason: String? {
        Self.makeUnavailableReason(from: currentSnapshot())
    }

    /// Short status label for Settings / Account (one status row).
    var modeTitle: String {
        let snap = currentSnapshot()
        switch snap.containerMode {
        case .cloudKit where snap.accountStatus == .available:
            return L10n.string("icloud.mode.active")
        case .cloudKit where snap.accountStatus == .temporarilyUnavailable:
            // Airplane / brief outage - not the same as permanent local-only.
            return L10n.string("icloud.mode.temporary")
        case .localFallback:
            return L10n.string("icloud.mode.local")
        case .cloudKit
            where snap.accountStatus == .noAccount
                || snap.accountStatus == .restricted:
            return L10n.string("icloud.mode.local")
        case .cloudKit, .unknown:
            return L10n.string("icloud.mode.checking")
        }
    }

    var needsICloudSignIn: Bool {
        let snap = currentSnapshot()
        return snap.containerMode != .localFallback && snap.accountStatus == .noAccount
    }

    /// True while a second device should not insert the default cash account yet.
    var shouldDeferLedgerSeed: Bool {
        Self.shouldDeferLedgerSeed(currentSnapshot())
    }

    /// True while CloudKit may still be pulling the first remote ledger (blocks Initial Balance).
    var waitingForCloudData: Bool {
        Self.isWaitingForInitialImport(currentSnapshot()) || currentSnapshot().isImporting
    }

    /// Extra Mac (Designed for iPhone) hint when waiting - push-driven import is less reliable.
    var macSyncHint: String? {
        #if os(iOS)
        guard ProcessInfo.processInfo.isiOSAppOnMac, waitingForCloudData else { return nil }
        return L10n.string("icloud.status.macWaitingHint")
        #else
        return nil
        #endif
    }

    /// Pull account status again (and ensure event observers are running).
    func retry() {
        startIfNeeded()
        refreshAccountStatus()
    }

    // MARK: - Internals

    private func currentSnapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return snapshot
    }

    private func mutateSnapshot(_ body: (inout Snapshot) -> Void) {
        lock.lock()
        body(&snapshot)
        let published = snapshot
        lock.unlock()
        publish(published)
    }

    private func publish(_ snap: Snapshot) {
        let apply = { [weak self] in
            guard let self else { return }
            if self.containerMode != snap.containerMode {
                self.containerMode = snap.containerMode
            }
            if self.accountStatus != snap.accountStatus {
                self.accountStatus = snap.accountStatus
            }
            if self.lastSyncAt != snap.lastSyncAt {
                self.lastSyncAt = snap.lastSyncAt
            }
            if self.lastEventError != snap.lastEventError {
                self.lastEventError = snap.lastEventError
            }
            if self.openErrorDescription != snap.openErrorDescription {
                self.openErrorDescription = snap.openErrorDescription
            }
            if self.isImportingOrExporting != snap.isImportingOrExporting {
                self.isImportingOrExporting = snap.isImportingOrExporting
            }
            if self.hasCompletedImportOnce != snap.hasCompletedImportOnce {
                self.hasCompletedImportOnce = snap.hasCompletedImportOnce
            }
            if self.seedWaitTimedOut != snap.seedWaitTimedOut {
                self.seedWaitTimedOut = snap.seedWaitTimedOut
            }
            if self.isImporting != snap.isImporting {
                self.isImporting = snap.isImporting
            }
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    private func handleCloudKitEvent(_ note: Notification) {
        guard
            let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event
        else { return }

        var settledImport = false
        mutateSnapshot { snap in
            switch event.type {
            case .setup:
                snap.isImportingOrExporting = event.endDate == nil
            case .import:
                snap.isImporting = event.endDate == nil
                snap.isImportingOrExporting = event.endDate == nil
                if let end = event.endDate, event.succeeded {
                    snap.lastSyncAt = end
                    UserDefaults.standard.set(end.timeIntervalSince1970, forKey: Self.lastSyncKey)
                    snap.lastEventError = nil
                    if !snap.hasCompletedImportOnce {
                        snap.hasCompletedImportOnce = true
                        UserDefaults.standard.set(true, forKey: Self.completedImportKey)
                        settledImport = true
                    }
                }
            case .export:
                snap.isImportingOrExporting = event.endDate == nil || snap.isImporting
                if let end = event.endDate, event.succeeded {
                    // Export success alone is not proof the remote ledger was pulled.
                    snap.lastSyncAt = end
                    UserDefaults.standard.set(end.timeIntervalSince1970, forKey: Self.lastSyncKey)
                    snap.lastEventError = nil
                }
            @unknown default:
                break
            }
            if let error = event.error {
                // ZoneDeleted / Zone Not Found after CloudKit Dev reset: Core Data clears
                // mirroring tokens and re-exports the local private ledger. That is expected
                // recovery — do not surface a fatal Settings error or keep alarming the user.
                if Self.isZoneResetError(error) {
                    snap.lastEventError = nil
                    Task { @MainActor in
                        SharedBudgetService.shared.refreshAccountAndBootstrap()
                    }
                } else {
                    snap.lastEventError = error.localizedDescription
                }
            }
        }
        if settledImport {
            postSettled()
        }
    }

    /// NSPersistentCloudKitContainer ZoneDeleted / zoneNotFound (often after Dev Environment Reset).
    private static func isZoneResetError(_ error: Error) -> Bool {
        if SharedCloudKitError.isMissingZone(error) { return true }
        let ns = error as NSError
        let blob = "\(ns.domain) \(ns.code) \(ns.localizedDescription)".lowercased()
        return blob.contains("zonedeleted")
            || blob.contains("zone not found")
            || blob.contains("zone does not exist")
    }

    private func startSeedWaitIfNeeded() {
        lock.lock()
        let already = seedWaitStarted || snapshot.hasCompletedImportOnce || snapshot.seedWaitTimedOut
        if !already { seedWaitStarted = true }
        lock.unlock()
        guard !already else { return }

        Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.seedWaitNanoseconds)
            guard let self else { return }
            var shouldPost = false
            self.mutateSnapshot { snap in
                guard !snap.hasCompletedImportOnce, !snap.seedWaitTimedOut else { return }
                snap.seedWaitTimedOut = true
                shouldPost = true
            }
            if shouldPost {
                self.postSettled()
            }
        }
    }

    private func postSettled() {
        let post = {
            NotificationCenter.default.post(name: Self.cloudStoreSettledNotification, object: nil)
        }
        if Thread.isMainThread {
            post()
        } else {
            DispatchQueue.main.async(execute: post)
        }
    }

    private static func shouldDeferLedgerSeed(_ snap: Snapshot) -> Bool {
        guard snap.containerMode == .cloudKit else { return false }
        if snap.hasCompletedImportOnce || snap.seedWaitTimedOut { return false }
        switch snap.accountStatus {
        case .noAccount, .restricted:
            return false
        case .available, .couldNotDetermine, .temporarilyUnavailable:
            return true
        @unknown default:
            return true
        }
    }

    private static func isWaitingForInitialImport(_ snap: Snapshot) -> Bool {
        shouldDeferLedgerSeed(snap)
    }

    private static func makeStatusSummary(from snap: Snapshot) -> String {
        let syncLabel: String
        if snap.containerMode == .localFallback {
            syncLabel = L10n.string("icloud.status.off")
        } else if snap.accountStatus == .available {
            syncLabel = L10n.string("icloud.status.on")
        } else {
            syncLabel = L10n.string("icloud.status.off")
        }

        var parts: [String] = [
            String(format: L10n.string("icloud.status.line"), syncLabel)
        ]

        if isWaitingForInitialImport(snap) || snap.isImporting {
            parts.append(L10n.string("icloud.status.waitingFirst"))
        } else if let lastSyncAt = snap.lastSyncAt {
            parts.append(
                String(
                    format: L10n.string("icloud.status.lastSynced"),
                    formatSyncDate(lastSyncAt)
                )
            )
        } else if snap.accountStatus == .available, snap.containerMode == .cloudKit {
            parts.append(L10n.string("icloud.status.waitingFirst"))
        }

        if let reason = makeUnavailableReason(from: snap) {
            parts.append(reason)
        }

        return parts.joined(separator: "\n")
    }

    private static func makeUnavailableReason(from snap: Snapshot) -> String? {
        if snap.containerMode == .localFallback {
            // Never surface raw CloudKit / SwiftData open errors in Settings UI.
            return L10n.string("icloud.status.fallbackGeneric")
        }
        switch snap.accountStatus {
        case .available:
            return nil
        case .noAccount:
            return L10n.string("icloud.status.noAccount")
        case .restricted:
            return L10n.string("icloud.status.restricted")
        case .couldNotDetermine:
            return L10n.string("icloud.status.unknown")
        case .temporarilyUnavailable:
            return L10n.string("icloud.status.temporary")
        @unknown default:
            return L10n.string("icloud.status.unknown")
        }
    }

    private static func formatSyncDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
