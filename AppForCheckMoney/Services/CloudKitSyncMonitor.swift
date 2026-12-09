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

    enum ContainerMode: String {
        case cloudKit
        case localFallback
        case unknown
    }

    private static let lastSyncKey = "icloud.sync.lastSuccess"

    private struct Snapshot: Equatable {
        var containerMode: ContainerMode = .unknown
        var accountStatus: CKAccountStatus = .couldNotDetermine
        var lastSyncAt: Date?
        var lastEventError: String?
        var openErrorDescription: String?
        var isImportingOrExporting = false
    }

    private let lock = NSLock()
    private var snapshot = Snapshot()
    private var didStart = false

    @Published private(set) var containerMode: ContainerMode = .unknown
    @Published private(set) var accountStatus: CKAccountStatus = .couldNotDetermine
    @Published private(set) var lastSyncAt: Date?
    @Published private(set) var lastEventError: String?
    @Published private(set) var openErrorDescription: String?
    @Published private(set) var isImportingOrExporting = false

    private init() {
        // All stored properties already have defaults; only seed lastSync under the lock
        // (avoid instance helpers that hop to main while `shared` is still constructing).
        if let ts = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? TimeInterval, ts > 0 {
            let date = Date(timeIntervalSince1970: ts)
            lock.lock()
            snapshot.lastSyncAt = date
            lock.unlock()
            lastSyncAt = date
        }
    }

    func noteContainerMode(_ mode: ContainerMode, openErrorDescription: String? = nil) {
        mutateSnapshot { snap in
            snap.containerMode = mode
            snap.openErrorDescription = openErrorDescription
        }
        startIfNeeded()
        refreshAccountStatus()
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
        }

        refreshAccountStatus()
    }

    func refreshAccountStatus() {
        let container = CKContainer(identifier: DataStore.cloudKitContainerID)
        container.accountStatus { [weak self] status, error in
            self?.mutateSnapshot { snap in
                snap.accountStatus = status
                if let error {
                    snap.lastEventError = error.localizedDescription
                }
            }
        }
    }

    /// Compact multi-line summary (legacy / accessibility). Prefer `modeTitle` + `lastSyncLine` in Settings.
    var statusSummary: String {
        let snap = currentSnapshot()
        return Self.makeStatusSummary(from: snap)
    }

    /// Last successful sync line only (no “sync: on/off” duplicate of the status row).
    var lastSyncLine: String {
        let snap = currentSnapshot()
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
        case .localFallback:
            return L10n.string("icloud.mode.local")
        case .cloudKit
            where snap.accountStatus == .noAccount
                || snap.accountStatus == .restricted
                || snap.accountStatus == .temporarilyUnavailable:
            return L10n.string("icloud.mode.local")
        case .cloudKit, .unknown:
            return L10n.string("icloud.mode.checking")
        }
    }

    var needsICloudSignIn: Bool {
        let snap = currentSnapshot()
        return snap.containerMode != .localFallback && snap.accountStatus == .noAccount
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

        mutateSnapshot { snap in
            switch event.type {
            case .setup:
                snap.isImportingOrExporting = event.endDate == nil
            case .import, .export:
                snap.isImportingOrExporting = event.endDate == nil
                if let end = event.endDate, event.succeeded {
                    snap.lastSyncAt = end
                    UserDefaults.standard.set(end.timeIntervalSince1970, forKey: Self.lastSyncKey)
                    snap.lastEventError = nil
                }
            @unknown default:
                break
            }
            if let error = event.error {
                snap.lastEventError = error.localizedDescription
            }
        }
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

        if let lastSyncAt = snap.lastSyncAt {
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
            if let openErrorDescription = snap.openErrorDescription, !openErrorDescription.isEmpty {
                return String(
                    format: L10n.string("icloud.status.fallbackReason"),
                    openErrorDescription
                )
            }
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
