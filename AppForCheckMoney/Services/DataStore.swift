import Foundation
import SwiftData

enum DataStore {
    /// Builds the SwiftData container.
    /// CloudKit (`.automatic`) needs a **paid** Apple Developer team + iCloud capability.
    /// Personal Team launch always stays **local-only** so a prefer-flag never orphans the ledger
    /// into an empty CloudKit store. The preference is stored for a future paid-team build.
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

        // Personal Team: never open CloudKit — prefer flag is aspirational until paid team.
        let local = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [local])
    }

    /// Honest status for Settings UI.
    static var iCloudStatusMessage: String {
        let prefer = UserDefaults.standard.bool(forKey: "settings.icloud.prefer")
        if !prefer {
            return L10n.string("icloud.off")
        }
        return L10n.string("icloud.personalTeamNote")
    }

    /// True when the prefer flag is on but CloudKit is gated (Personal Team).
    static var iCloudPreferGated: Bool {
        UserDefaults.standard.bool(forKey: "settings.icloud.prefer")
    }
}
