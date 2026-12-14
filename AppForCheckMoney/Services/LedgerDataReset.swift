import Foundation
import SwiftData
import WidgetKit

/// Full ledger wipe from Settings — deletes SwiftData rows (CloudKit syncs the deletes),
/// clears related local caches, then reseeds defaults via `SeedData.ensureDefaults`
/// (cash account still respects `CloudKitSyncMonitor.shouldDeferLedgerSeed`).
enum LedgerDataReset {
    @MainActor
    static func wipeAll(in context: ModelContext, settings: AppSettingsStore) throws {
        try deleteAll(MoneyTransaction.self, in: context)
        try deleteAll(MoneyGoal.self, in: context)
        try deleteAll(MoneyDebt.self, in: context)
        try deleteAll(RecurringRule.self, in: context)
        try deleteAll(MoneyCategory.self, in: context)
        try deleteAll(MoneyAccount.self, in: context)
        try deleteAll(MoneySpace.self, in: context)
        try context.save()

        settings.resetLedgerRelatedPreferences()
        InitialBalanceStore.clearShownFlag()
        SharedCategoryLearning.clearAll()
        MerchantCategoryRules.resetAll()
        SharedWidgetSnapshotStore.clear()
        _ = SharedWidgetQuickActionStore.consume()
        AccountLimitService.clearAllFireStates()
        UserDefaults.standard.removeObject(forKey: AccountLedger.goalPiggyMigrationFlagKey)
        try? LocalSyncStore.writeSnapshot(.empty)
        try? LocalSyncStore.writePendingAdds([])
        ApplePayOfferStore.clearForDataReset()
        VoiceLockTipStore.clearForDataReset()
        SpeechRecognitionLanguage.clearForDataReset()
        // Shared CKShare JSON cache must not survive a full wipe (audit S3/E3).
        SharedBudgetService.shared.clearLocalAfterDisconnect()

        // Categories reseed when empty; cash account defers while CloudKit first-import waits.
        SeedData.ensureDefaults(in: context)

        PhoneWatchSync.shared.pushSnapshot()
        let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []
        let transactions = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        WidgetSnapshotStore.publish(
            transactions: transactions,
            displayCurrency: CurrencySettings.shared.displayCurrency,
            settings: settings,
            accounts: accounts
        )
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func deleteAll<T: PersistentModel>(
        _ type: T.Type,
        in context: ModelContext
    ) throws {
        let items = try context.fetch(FetchDescriptor<T>())
        for item in items {
            context.delete(item)
        }
    }
}
