import Foundation
import Combine
import CloudKit
import CoreData

/// Live iCloud / CloudKit sync status for Settings (no extra account system).
@MainActor
final class CloudKitSyncMonitor: ObservableObject {
    static let shared = CloudKitSyncMonitor()

    enum ContainerMode: String {
        case cloudKit
        case localFallback
        case unknown
    }

    private static let lastSyncKey = "icloud.sync.lastSuccess"

    @Published private(set) var containerMode: ContainerMode = .unknown
    @Published private(set) var accountStatus: CKAccountStatus = .couldNotDetermine
    @Published private(set) var lastSyncAt: Date?
    @Published private(set) var lastEventError: String?
    @Published private(set) var openErrorDescription: String?
    @Published private(set) var isImportingOrExporting = false

    private var didStart = false

    private init() {
        if let ts = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? TimeInterval, ts > 0 {
            lastSyncAt = Date(timeIntervalSince1970: ts)
        }
    }

    func noteContainerMode(_ mode: ContainerMode, openErrorDescription: String? = nil) {
        containerMode = mode
        self.openErrorDescription = openErrorDescription
        startIfNeeded()
        refreshAccountStatus()
    }

    func startIfNeeded() {
        guard !didStart else { return }
        didStart = true

        NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            Task { @MainActor in
                self?.handleCloudKitEvent(note)
            }
        }

        NotificationCenter.default.addObserver(
            forName: Notification.Name.CKAccountChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAccountStatus()
            }
        }

        refreshAccountStatus()
    }

    func refreshAccountStatus() {
        let container = CKContainer(identifier: DataStore.cloudKitContainerID)
        container.accountStatus { [weak self] status, error in
            Task { @MainActor in
                self?.accountStatus = status
                if let error {
                    self?.lastEventError = error.localizedDescription
                }
            }
        }
    }

    /// Compact Settings row: "iCloud sync: on/off, last synced …" + reason when off.
    var statusSummary: String {
        let syncLabel: String
        if containerMode == .localFallback {
            syncLabel = L10n.string("icloud.status.off")
        } else if accountStatus == .available {
            syncLabel = L10n.string("icloud.status.on")
        } else {
            syncLabel = L10n.string("icloud.status.off")
        }

        var parts: [String] = [
            String(format: L10n.string("icloud.status.line"), syncLabel)
        ]

        if let lastSyncAt {
            parts.append(
                String(
                    format: L10n.string("icloud.status.lastSynced"),
                    Self.formatSyncDate(lastSyncAt)
                )
            )
        } else if accountStatus == .available, containerMode == .cloudKit {
            parts.append(L10n.string("icloud.status.waitingFirst"))
        }

        if let reason = unavailableReason {
            parts.append(reason)
        }

        return parts.joined(separator: "\n")
    }

    var unavailableReason: String? {
        if containerMode == .localFallback {
            if let openErrorDescription, !openErrorDescription.isEmpty {
                return String(
                    format: L10n.string("icloud.status.fallbackReason"),
                    openErrorDescription
                )
            }
            return L10n.string("icloud.status.fallbackGeneric")
        }
        switch accountStatus {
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

    private func handleCloudKitEvent(_ note: Notification) {
        guard
            let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event
        else { return }

        switch event.type {
        case .setup:
            isImportingOrExporting = event.endDate == nil
        case .import, .export:
            isImportingOrExporting = event.endDate == nil
            if let end = event.endDate, event.succeeded {
                lastSyncAt = end
                UserDefaults.standard.set(end.timeIntervalSince1970, forKey: Self.lastSyncKey)
                lastEventError = nil
            }
        @unknown default:
            break
        }

        if let error = event.error {
            lastEventError = error.localizedDescription
        }
    }

    private static func formatSyncDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
