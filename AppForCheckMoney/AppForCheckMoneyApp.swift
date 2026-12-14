import SwiftUI
import SwiftData
import AppIntents
import WidgetKit

@main
struct AppForCheckMoneyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private let container: ModelContainer?

    init() {
        // Keep cold path light: font + store open only. CloudKit / KVS / speech-adjacent
        // mirrors and ledger catch-up start after the first frame (see deferredBootstrap).
        BynCurrencySymbol.registerFontIfNeeded()
        #if DEBUG
        CurrencyAmountFormat.runDebugSelfTest()
        LedgerBackup.runDebugSelfTest()
        for code in AppCurrency.allCases {
            precondition(
                !code.localizedTitle.contains(BynCurrencySymbol.character),
                "localizedTitle must stay PUA-free for \(code.code)"
            )
            precondition(
                !code.menuSafeTitle.contains(BynCurrencySymbol.character),
                "menuSafeTitle must stay PUA-free for \(code.code)"
            )
            precondition(
                !code.pickerLabel.contains(BynCurrencySymbol.character),
                "pickerLabel must stay PUA-free for \(code.code)"
            )
        }
        #endif
        ReminderService.installNotificationDelegate()
        do {
            let built = try DataStore.makeContainer()
            container = built
            // Categories / accounts seed is required before first Home paint.
            SeedData.ensureDefaults(in: built.mainContext)
        } catch {
            container = nil
            #if DEBUG
            print("Persistent store open failed: \(error.localizedDescription)")
            #endif
        }
        Self.deferredBootstrap(container: container)
    }

    /// Side effects that used to run in `init` and stretched the black launch gap.
    private static func deferredBootstrap(container: ModelContainer?) {
        Task(priority: .utility) { @MainActor in
            UbiquitousSettingsMirror.start()
            MerchantCategoryRules.startSync()
            _ = ProfileStore.shared
            CloudKitSyncMonitor.shared.startIfNeeded()
            if let context = container?.mainContext {
                EnabledCurrencies.shared.refreshFromLedger(context: context)
                _ = RecurringEngine.applyDue(in: context)
                _ = LedgerDeduper.mergeDuplicates(in: context)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            if let container {
                AppRootHost()
                    .environmentObject(AppSettingsStore.shared)
                    .onOpenURL { url in
                        guard AppLockService.allowsDataWrites else { return }
                        if IncomingDraftStore.shared.handle(url: url) { return }
                        IncomingDraftStore.shared.handleOpenedFile(url: url)
                    }
                    .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                        guard AppLockService.allowsDataWrites else { return }
                        if let url = activity.webpageURL {
                            _ = IncomingDraftStore.shared.handle(url: url)
                        }
                    }
                    .modelContainer(container)
            } else {
                PersistentStoreFailureView()
            }
        }
    }
}

/// Blocking error — never silently fall back to an in-memory ledger.
struct PersistentStoreFailureView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.largeTitle.weight(.light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            L10n.text("store.failedTitle")
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            L10n.text("store.failedBody")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .accessibilityElement(children: .combine)
    }
}

/// Owns lock, onboarding, launch wow, WCSession, recurring catch-up, widget snapshot.
private struct AppRootHost: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var settings: AppSettingsStore

    @Query private var transactions: [MoneyTransaction]
    @Query private var recurringRules: [RecurringRule]
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]
    @Query(sort: \MoneyGoal.createdAt, order: .reverse) private var goals: [MoneyGoal]
    @ObservedObject private var currencySettings = CurrencySettings.shared
    @ObservedObject private var launchWow = LaunchWowStore.shared
    @ObservedObject private var syncMonitor = CloudKitSyncMonitor.shared

    @State private var unlocked = false
    @State private var showBareRublePrompt = false
    @State private var showInitialBalancePrompt = false
    @State private var showApplePayOffer = false
    @State private var showApplePayGuide = false
    /// Bumps when the calendar day, clock, or time zone changes while the app is alive
    /// so “today” totals and Live Activity refresh without a cold relaunch.
    @State private var calendarEpoch = 0
    /// Coalesces Keychain + WidgetCenter + Live Activity work during Home animation storms.
    @State private var publishWidgetTask: Task<Void, Never>?

    private var isUnlocked: Bool { !settings.lockEnabled || unlocked }

    private var transactionsSignature: [String] {
        transactions.map { tx -> String in
            "\(tx.id):\(tx.amount):\(tx.type.rawValue):\(tx.accountId):\(tx.currency.rawValue):\(tx.date.timeIntervalSince1970)"
        }
    }

    private var accountsSignature: [String] {
        accounts.map { account -> String in
            "\(account.id):\(account.includeInHome):\(account.isArchived):\(account.openingBalance):\(account.currency.rawValue)"
        }
    }

    /// After onboarding: optional LaunchWow.
    private var canShowLaunchWow: Bool {
        isUnlocked
            && settings.onboardingDone
            && launchWow.phase == .cold
    }

    var body: some View {
        observedRoot
    }

    // Split so Release type-checking of the long modifier chain stays within limits.
    private var rootStack: some View {
        ZStack {
            RootTabView()
                .environment(\.launchHomePulseToken, launchWow.homePulseToken)
                .id(calendarEpoch)

            if settings.lockEnabled && !unlocked {
                AppLockGate { unlocked = true }
                    .transition(.opacity)
                    .zIndex(2)
            }

            // First-install mic+cards splash — after onboarding.
            // Stable id keeps SwiftUI from recreating the overlay on EnvironmentObject churn.
            if canShowLaunchWow {
                LaunchWowOverlay(mode: .cold) {
                    launchWow.finishOverlay()
                }
                .id("launch-wow-cold")
                .transition(.opacity)
                .zIndex(4)
            }

            // Above LaunchWow so first-launch / Settings replay is never hidden under splash.
            if !settings.onboardingDone {
                OnboardingView { settings.onboardingDone = true }
                    .transition(.opacity)
                    .zIndex(8)
            }

            LimitNoticeBannerOverlay()
                .zIndex(7)

            QuietMilestoneOverlay()
                .zIndex(7.5)
        }
        .sheet(isPresented: $showBareRublePrompt, onDismiss: {
            considerInitialBalancePrompt()
            considerApplePayOffer()
        }) {
            BareRublePromptSheet {
                showBareRublePrompt = false
            }
            .checkMoneyAppearance(settings)
        }
        .sheet(isPresented: $showInitialBalancePrompt, onDismiss: {
            considerApplePayOffer()
        }) {
            InitialBalancePromptSheet(accounts: accounts) {
                showInitialBalancePrompt = false
            }
            .checkMoneyAppearance(settings)
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showApplePayOffer, onDismiss: {
            // Any dismiss (Setup / Later / swipe) counts once - avoid re-offer loops.
            ApplePayOfferStore.markOffered()
        }) {
            ApplePayOfferSheet(
                onOpenGuide: {
                    ApplePayOfferStore.markOffered()
                    showApplePayOffer = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showApplePayGuide = true
                    }
                },
                onDismiss: {
                    ApplePayOfferStore.markOffered()
                    showApplePayOffer = false
                }
            )
            .checkMoneyAppearance(settings)
        }
        .sheet(isPresented: $showApplePayGuide) {
            NavigationStack { ApplePayGuideView() }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .checkMoneyAppearance(settings)
        }
        .checkMoneyAppearance(settings)
        // Locale only — do NOT `.id(language)` here: that recreates TabView/Navigation
        // and drops Settings sheet + scroll/section state (resets to Home).
        // Single source of truth with L10n.uiLocale / preferredLanguage UserDefaults.
        .environment(\.locale, settings.preferredLanguage.locale)
    }

    private var lifecycleRoot: some View {
        rootStack
        .onAppear {
            settings.refreshResolvedColorScheme()
            syncLockState()
            if !settings.lockEnabled {
                unlocked = true
                considerLaunchWowIfReady()
            } else {
                launchWow.deferColdUntilUnlock()
            }
            SeedData.ensureLedgerDefaults(in: modelContext)
            bootstrapCategoryLearningIfNeeded()
            currencySettings.applyBareRubleDefaultIfNeeded()
            considerBareRublePrompt()
            considerInitialBalancePrompt()
            considerApplePayOffer()
            Task { @MainActor in
                // After first frame / LaunchWow path — never block cold splash.
                PhoneWatchSync.shared.start(modelContext: modelContext)
                let ok = await ReminderService.apply(
                    enabled: settings.reminderEnabled,
                    hour: settings.reminderHour
                )
                if settings.reminderEnabled && !ok {
                    settings.reminderEnabled = false
                    settings.reminderDeniedBanner = true
                } else if ok {
                    settings.reminderDeniedBanner = false
                }
                await ReminderService.scheduleRecurringDayBefore(rules: recurringRules)
                AccountLimitService.migrateFireStateIfNeeded()
                await AccountLimitService.evaluateAllAndNotify(
                    accounts: accounts,
                    transactions: transactions,
                    settings: settings
                )
                evaluateQuietMilestones()
            }
            publishWidget()
            // Refresh Siri / Spotlight phrase bindings after install or locale changes.
            CheckMoneyShortcuts.updateAppShortcutParameters()
        }
        .onChange(of: unlocked) { _, isOn in
            syncLockState()
            if isOn {
                // Do not start LaunchWow while onboarding still owns the screen.
                considerLaunchWowIfReady()
                // Home stays mounted under the lock gate; re-run deferred Control Center /
                // Action Button / widget quick-actions that bailed while locked.
                NotificationCenter.default.post(name: .checkMoneyDidUnlock, object: nil)
                PhoneWatchSync.shared.mergePendingFromWatch()
                // Restore live Watch glance after lock-time empty push (V4-P1-UNLOCK).
                PhoneWatchSync.shared.pushSnapshot()
                publishWidget()
            } else if settings.lockEnabled {
                clearWidgetsForAppLock()
            }
        }
        .onChange(of: settings.appearance) { _, _ in
            // Appearance raw only — resolvedColorScheme equality-guard avoids publish storms.
            settings.refreshResolvedColorScheme()
            // Skip widget republish while cold splash owns the screen (Keychain + timeline reload).
            if launchWow.phase != .cold {
                publishWidget()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                if settings.lockEnabled {
                    unlocked = false
                    syncLockState()
                    clearWidgetsForAppLock()
                } else {
                    syncLockState()
                    publishWidget()
                }
                launchWow.onBackground()
            case .active:
                // Re-resolve System after background (device theme may have changed).
                settings.refreshResolvedColorScheme()
                CloudKitSyncMonitor.shared.refreshAccountStatus()
                _ = RecurringEngine.applyDue(in: modelContext)
                _ = LedgerDeduper.mergeDuplicates(in: modelContext)
                PhoneWatchSync.shared.refreshAfterForeground()
                Task {
                    await ReminderService.scheduleRecurringDayBefore(rules: recurringRules)
                    await AccountLimitService.evaluateAllAndNotify(
                        accounts: accounts,
                        transactions: transactions,
                        settings: settings
                    )
                    evaluateQuietMilestones()
                }
                launchWow.onBecameActive(unlocked: isUnlocked, reduceMotion: reduceMotion)
                publishWidget()
                considerInitialBalancePrompt()
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name.NSCalendarDayChanged)) { _ in
            bumpCalendarEpoch()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name.NSSystemTimeZoneDidChange)) { _ in
            bumpCalendarEpoch()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name.NSSystemClockDidChange)) { _ in
            bumpCalendarEpoch()
        }
    }

    private func bumpCalendarEpoch() {
        calendarEpoch &+= 1
        publishWidget()
        Task {
            await AccountLimitService.evaluateAllAndNotify(
                accounts: accounts,
                transactions: transactions,
                settings: settings
            )
        }
    }

    private var syncObservedRoot: some View {
        lifecycleRoot
        .onReceive(NotificationCenter.default.publisher(for: CloudKitSyncMonitor.cloudStoreSettledNotification)) { _ in
            settleCloudKitLedger()
        }
        .onReceive(NotificationCenter.default.publisher(for: .checkMoneySharedBudgetDidReset)) { _ in
            clearMoneySpaceShareMirrors()
        }
        .onChange(of: syncMonitor.hasCompletedImportOnce) { _, done in
            if done { settleCloudKitLedger() }
        }
        .onChange(of: syncMonitor.seedWaitTimedOut) { _, timedOut in
            if timedOut { settleCloudKitLedger() }
        }
        .onChange(of: syncMonitor.isImporting) { _, importing in
            if !importing {
                _ = LedgerDeduper.mergeDuplicates(in: modelContext)
                considerInitialBalancePrompt()
            }
        }
        .onChange(of: recurringRules.count) { _, _ in
            Task { await ReminderService.scheduleRecurringDayBefore(rules: recurringRules) }
        }
        .onChange(of: settings.lockEnabled) { _, enabled in
            unlocked = !enabled
            syncLockState()
            if enabled {
                if !unlocked { clearWidgetsForAppLock() }
            } else {
                considerLaunchWowIfReady()
                publishWidget()
            }
        }
    }

    private var observedRoot: some View {
        syncObservedRoot
        .onChange(of: transactions.count) { _, _ in
            publishWidget()
            evaluateQuietMilestones()
        }
        .onChange(of: transactionsSignature) { _, _ in
            EnabledCurrencies.shared.refreshFromLedger(context: modelContext)
            publishWidget()
        }
        .onChange(of: accounts.count) { _, _ in
            publishWidget()
        }
        .onChange(of: accountsSignature) { _, _ in
            EnabledCurrencies.shared.refreshFromLedger(context: modelContext)
            publishWidget()
        }
        .onChange(of: currencySettings.displayCurrency) { _, _ in
            publishWidget()
        }
        .onChange(of: settings.onboardingDone) { _, done in
            if done {
                considerBareRublePrompt()
                considerInitialBalancePrompt()
                considerApplePayOffer()
                considerLaunchWowIfReady()
            }
        }
        .onChange(of: settings.preferredLanguage) { _, _ in
            publishWidget()
            PhoneWatchSync.shared.pushSnapshot()
            CheckMoneyShortcuts.updateAppShortcutParameters()
        }
        .onChange(of: settings.liveActivityEnabled) { _, enabled in
            if enabled {
                publishWidget()
            }
        }
        .onChange(of: settings.budgetEnabled) { _, _ in
            publishWidget()
        }
        .onChange(of: settings.budgetAmount) { _, _ in
            publishWidget()
        }
        .onReceive(NotificationCenter.default.publisher(for: .checkMoneyLiveActivityShouldRefresh)) { _ in
            publishWidget()
        }
        .onChange(of: launchWow.phase) { _, _ in
            considerBareRublePrompt()
            considerInitialBalancePrompt()
            considerApplePayOffer()
        }
    }

    private func considerBareRublePrompt() {
        guard settings.onboardingDone else {
            showBareRublePrompt = false
            return
        }
        currencySettings.applyBareRubleDefaultIfNeeded()
        showBareRublePrompt = currencySettings.shouldAskBareRubleMeaning
            && launchWow.phase != .cold
    }

    /// After LaunchWow (and after BareRuble if both apply). Opening balance only.
    private func considerInitialBalancePrompt() {
        guard settings.onboardingDone else {
            showInitialBalancePrompt = false
            return
        }
        guard launchWow.phase != .cold else {
            showInitialBalancePrompt = false
            return
        }
        // Do not stack over BareRuble — show after it dismisses.
        guard !showBareRublePrompt, !currencySettings.shouldAskBareRubleMeaning else {
            showInitialBalancePrompt = false
            return
        }
        // Second device: wait for CloudKit import so we do not offer a zero-balance prompt
        // (or write a local opening) before remote accounts/txs arrive.
        guard !syncMonitor.waitingForCloudData else {
            showInitialBalancePrompt = false
            return
        }
        showInitialBalancePrompt = InitialBalanceStore.shouldOffer(
            onboardingDone: settings.onboardingDone,
            transactionCount: transactions.count,
            accounts: accounts
        )
    }

    /// Re-seed / dedupe after CloudKit import settles (or seed-wait times out).
    private func settleCloudKitLedger() {
        SeedData.ensureDefaults(in: modelContext)
        _ = LedgerDeduper.mergeDuplicates(in: modelContext)
        considerInitialBalancePrompt()
        considerApplePayOffer()
        publishWidget()
    }

    /// Wipe stale MoneySpace share mirrors after CMShare zone loss. Private txs/accounts/goals stay.
    private func clearMoneySpaceShareMirrors() {
        let spaces = (try? modelContext.fetch(FetchDescriptor<MoneySpace>())) ?? []
        var changed = false
        for space in spaces where !space.shareZoneName.isEmpty
            || !space.shareRecordName.isEmpty
            || !space.shareStatusRaw.isEmpty
            || space.shareURLString != nil
        {
            space.clearShareMirrors()
            changed = true
        }
        if changed {
            try? modelContext.save()
        }
    }

    /// Soft one-shot after other first-run sheets — never blocks Home.
    private func considerApplePayOffer() {
        guard settings.onboardingDone else {
            showApplePayOffer = false
            return
        }
        let balancePending = InitialBalanceStore.shouldOffer(
            onboardingDone: settings.onboardingDone,
            transactionCount: transactions.count,
            accounts: accounts
        )
        showApplePayOffer = ApplePayOfferStore.shouldOffer(
            onboardingDone: settings.onboardingDone,
            launchWowCold: launchWow.phase == .cold,
            bareRublePending: showBareRublePrompt || currencySettings.shouldAskBareRubleMeaning,
            initialBalancePending: showInitialBalancePrompt || balancePending
        )
    }

    /// Cold splash waits until onboarding is done.
    private func considerLaunchWowIfReady() {
        guard isUnlocked, settings.onboardingDone else { return }
        // Consume Face ID–deferred cold, then ensure cold launch if nothing was pending.
        launchWow.onUnlocked(reduceMotion: reduceMotion)
        launchWow.considerColdLaunch(reduceMotion: reduceMotion)
        if reduceMotion {
            launchWow.notifyHomeReadyIfNeeded()
        }
    }

    private func syncLockState() {
        AppLockService.isSessionUnlocked = isUnlocked
    }

    /// Face ID cover: locked widget sentinel + empty Watch push + end Live Activity so Lock Screen money is not visible while the app UI is locked.
    private func clearWidgetsForAppLock() {
        publishWidgetTask?.cancel()
        SharedWidgetSnapshotStore.publishLocked()
        // Watch glance lives on the Watch target — push empty WCSession snapshot (not SharedWatchGlanceStore; iOS target does not compile that file).
        PhoneWatchSync.shared.pushEmptyForAppLock()
        LiveActivityController.endAll(dismissal: .immediate)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func publishWidget() {
        publishWidgetTask?.cancel()
        // While App Lock is covering the UI, never republish balances to widgets / Live Activity.
        if settings.lockEnabled, !unlocked {
            clearWidgetsForAppLock()
            return
        }
        let txs = transactions
        let currency = currencySettings.displayCurrency
        let appSettings = settings
        let accts = accounts
        publishWidgetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            if appSettings.lockEnabled, !AppLockService.isSessionUnlocked {
                SharedWidgetSnapshotStore.publishLocked()
                LiveActivityController.endAll(dismissal: .immediate)
                WidgetCenter.shared.reloadAllTimelines()
                return
            }
            WidgetSnapshotStore.publish(
                transactions: txs,
                displayCurrency: currency,
                settings: appSettings,
                accounts: accts
            )
        }
    }

    private func evaluateQuietMilestones() {
        QuietMilestoneService.evaluateAmbient(
            accounts: accounts,
            transactions: transactions,
            goals: goals,
            settings: settings
        )
    }

    /// One-shot: seed merchant/keyword → category weights from existing notes.
    private func bootstrapCategoryLearningIfNeeded() {
        let rows: [(note: String, categoryId: String)] = transactions.compactMap { tx in
            guard let note = tx.note?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !note.isEmpty
            else { return nil }
            return (note, tx.categoryId)
        }
        SharedCategoryLearning.bootstrapFromHistoryIfNeeded(notesAndCategoryIds: rows)
    }
}
