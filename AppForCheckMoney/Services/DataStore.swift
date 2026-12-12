import Foundation
import SwiftData

enum DataStore {
    /// Single iCloud container for private SwiftData sync and CKShare family budget/goals.
    /// Must match app entitlements + Developer Portal (do not add a second container).
    static let cloudKitContainerID = "iCloud.com.jdemchenko.CheckMoney"

    /// Builds the SwiftData container with CloudKit private DB when possible.
    /// Same configuration path always (no prefer-flag store switch) so local ledger
    /// is not orphaned into a second empty store. If CloudKit configuration fails
    /// (missing entitlement / schema), falls back to local-only without crashing.
    static func makeContainer() throws -> ModelContainer {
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
            CloudKitSyncMonitor.shared.noteContainerMode(.cloudKit)
            return container
        } catch {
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
