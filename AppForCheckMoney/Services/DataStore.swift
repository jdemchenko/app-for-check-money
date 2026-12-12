import Foundation
import SwiftData

enum DataStore {
    /// Single iCloud container for private SwiftData sync and CKShare family budget/goals.
    /// Must match app entitlements + Developer Portal (do not add a second container).
    static let cloudKitContainerID = "iCloud.com.jdemchenko.CheckMoney"

    /// Remembers a prior successful CloudKit open so Shortcuts cannot fall back to a
    /// separate on-device store while the UI book already lives in iCloud.
    private static let cloudOpenedOnceKey = "icloud.container.openedOnce"

    private static let lock = NSLock()
    /// Process-wide cache so App Intents / Shortcuts reuse the same store as the UI
    /// and never open a second local fallback while the app already holds CloudKit.
    private static var cachedContainer: ModelContainer?

    /// Builds the SwiftData container with CloudKit private DB when possible.
    /// Same configuration path always (no prefer-flag store switch) so local ledger
    /// is not orphaned into a second empty store. If CloudKit configuration fails
    /// on a first install, falls back to local-only without crashing.
    /// Cached after the first successful open in this process.
    static func makeContainer() throws -> ModelContainer {
        lock.lock()
        if let cachedContainer {
            lock.unlock()
            return cachedContainer
        }
        lock.unlock()

        let built = try openContainer()

        lock.lock()
        if let cachedContainer {
            lock.unlock()
            return cachedContainer
        }
        cachedContainer = built
        lock.unlock()
        return built
    }

    private static func openContainer() throws -> ModelContainer {
        let schema = Schema([
            MoneyTransaction.self,
            MoneyCategory.self,
            RecurringRule.self,
            MoneyAccount.self,
            MoneyGoal.self,
            MoneyDebt.self,
            MoneySpace.self,
        ])

        do {
            let cloud = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .private(cloudKitContainerID)
            )
            let container = try ModelContainer(for: schema, configurations: [cloud])
            UserDefaults.standard.set(true, forKey: cloudOpenedOnceKey)
            CloudKitSyncMonitor.shared.noteContainerMode(.cloudKit)
            return container
        } catch {
            // After a successful CloudKit open, never create a parallel local store
            // (Apple Pay / Siri would write where the UI never looks).
            if UserDefaults.standard.bool(forKey: cloudOpenedOnceKey) {
                throw error
            }
            let local = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .none
            )
            let container = try ModelContainer(for: schema, configurations: [local])
            CloudKitSyncMonitor.shared.noteContainerMode(
                .localFallback,
                openErrorDescription: describeOpenError(error)
            )
            return container
        }
    }

    /// Honest one-line status for Settings (prefer monitor for live UI).
    static var iCloudStatusMessage: String {
        CloudKitSyncMonitor.shared.statusSummary
    }

    /// Prefer failure reason + underlying error so Settings can show why CloudKit fell back.
    private static func describeOpenError(_ error: Error) -> String {
        let ns = error as NSError
        var parts: [String] = []
        let description = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        if !description.isEmpty { parts.append(description) }
        if let reason = ns.localizedFailureReason?.trimmingCharacters(in: .whitespacesAndNewlines),
           !reason.isEmpty,
           reason != description {
            parts.append(reason)
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error {
            let under = underlying.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            if !under.isEmpty, !parts.contains(under) {
                parts.append(under)
            }
        }
        if parts.isEmpty {
            parts.append("\(ns.domain) (\(ns.code))")
        }
        return parts.joined(separator: " - ")
    }
}
