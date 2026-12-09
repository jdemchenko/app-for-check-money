import Foundation
import SwiftData

enum DataStore {
    /// iCloud container — must match entitlements / developer portal.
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
                openErrorDescription: error.localizedDescription
            )
            return container
        }
    }

    /// Honest one-line status for Settings (prefer monitor for live UI).
    static var iCloudStatusMessage: String {
        CloudKitSyncMonitor.shared.statusSummary
    }
}
