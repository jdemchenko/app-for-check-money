import Foundation
import SwiftData
import WatchConnectivity

/// Phone-side sync: SwiftData glance snapshot → Documents cache + WatchConnectivity
/// when the Watch companion is installed. Soft-fails if Watch app is missing.
@MainActor
final class PhoneWatchSync: NSObject, ObservableObject {
    static let shared = PhoneWatchSync()

    @Published private(set) var lastPushAt: Date?
    @Published private(set) var isWatchReachable = false
    @Published private(set) var isWatchAppInstalled = false

    private var modelContext: ModelContext?
    private var session: WCSession?
    private var loggedMissingWatchApp = false

    private override init() {
        super.init()
    }

    func start(modelContext: ModelContext) {
        self.modelContext = modelContext
        guard WCSession.isSupported() else {
            pushSnapshot()
            return
        }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        self.session = session
        refreshWatchInstallState()
        pushSnapshot()
        mergePendingFromWatch()
    }

    /// Call after local saves so Watch glance stays fresh.
    func pushSnapshot() {
        // App Lock must never re-fill Watch with live money after empty push (V3-P0-6).
        guard AppLockService.allowsDataWrites else {
            pushEmptyForAppLock()
            return
        }
        guard let modelContext else { return }
        do {
            let snapshot = try buildSnapshot(in: modelContext)
            try? LocalSyncStore.writeSnapshot(snapshot)
            lastPushAt = .now
            pushContextIfWatchInstalled(snapshot)
        } catch {
            #if DEBUG
            print("PhoneWatchSync push failed: \(error)")
            #endif
        }
    }

    /// App Lock: push empty glance so Watch complications do not keep showing money (W1 / NEW-P1-11).
    func pushEmptyForAppLock() {
        let empty = WatchSnapshot.empty
        try? LocalSyncStore.writeSnapshot(empty)
        lastPushAt = .now
        pushContextIfWatchInstalled(empty)
    }

    func mergePendingFromWatch() {
        guard let modelContext else { return }
        let pending = LocalSyncStore.readPendingAdds()
        guard !pending.isEmpty else { return }
        // Companion writes while Face ID covers the phone must wait for unlock (audit WK2).
        guard AppLockService.allowsDataWrites else { return }

        var mergedIds = Set<String>()
        for item in pending {
            let pendingId = item.id
            let existing = FetchDescriptor<MoneyTransaction>(
                predicate: #Predicate { $0.id == pendingId }
            )
            if let found = try? modelContext.fetch(existing), !found.isEmpty {
                mergedIds.insert(pendingId)
                continue
            }
            guard item.amount > 0, item.amount.isFinite else {
                mergedIds.insert(pendingId)
                continue
            }
            if item.typeRaw == "transfer" {
                if mergeWatchTransfer(item, context: modelContext) {
                    mergedIds.insert(pendingId)
                }
                continue
            }
            let txType: TransactionType = item.typeRaw == "income" ? .income : .expense
            let rawAccount = item.accountId.trimmingCharacters(in: .whitespacesAndNewlines)
            // A shared-budget token is not a personal account. 1.x keeps the spend on cash.
            let accountId: String
            if rawAccount.isEmpty
                || (!ProductFeatures.sharedBudgetEnabled && VoiceLedgerDestination.isSharedSelection(rawAccount)) {
                accountId = AccountIDs.cashBYN
            } else {
                accountId = rawAccount
            }
            let tx = MoneyTransaction(
                id: pendingId,
                amount: item.amount,
                type: txType,
                categoryId: item.categoryId,
                note: item.note,
                date: item.date,
                createdAt: item.createdAt,
                source: .voice,
                currency: AppCurrency.parse(item.currencyRaw),
                accountId: accountId.isEmpty ? AccountIDs.cashBYN : accountId
            )
            modelContext.insert(tx)
            if let note = item.note, !note.isEmpty {
                SharedCategoryLearning.rememberObservation(
                    text: note,
                    categoryId: item.categoryId
                )
            }
            mergedIds.insert(pendingId)
        }
        try? modelContext.save()
        try? LocalSyncStore.clearPendingAdds(ids: mergedIds)
        pushSnapshot()
    }

    /// Watch transfer pending → paired ledger legs. `pending.id` is the shared `linkId`.
    private func mergeWatchTransfer(_ item: WatchPendingAdd, context: ModelContext) -> Bool {
        let linkId = item.id
        let existing = FetchDescriptor<MoneyTransaction>(
            predicate: #Predicate { $0.linkId == linkId }
        )
        if let found = try? context.fetch(existing), !found.isEmpty {
            return true
        }
        let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []
        let fromId: String = {
            let raw = item.accountId.trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty, accounts.contains(where: { $0.id == raw && !$0.isArchived }) {
                return raw
            }
            return AccountCatalog.primaryId(in: accounts)
        }()
        let toRaw = item.toAccountId.trimmingCharacters(in: .whitespacesAndNewlines)
        let toId: String = {
            if !toRaw.isEmpty, toRaw != fromId,
               accounts.contains(where: { $0.id == toRaw && !$0.isArchived }) {
                return toRaw
            }
            return accounts.first(where: { $0.id != fromId && !$0.isArchived })?.id ?? ""
        }()
        guard fromId != toId,
              let fromAccount = accounts.first(where: { $0.id == fromId }),
              let toAccount = accounts.first(where: { $0.id == toId })
        else { return false }
        let spoken = AppCurrency.parse(item.currencyRaw)
        let fromAmount = CurrencyConverter.convert(item.amount, from: spoken, to: fromAccount.currency)
        guard fromAmount > 0, fromAmount.isFinite else { return false }
        let pair = AccountLedger.makeAccountTransfer(
            amount: fromAmount,
            fromAccountId: fromAccount.id,
            toAccountId: toAccount.id,
            fromCurrency: fromAccount.currency,
            toCurrency: toAccount.currency,
            note: item.note,
            source: .voice,
            date: item.date,
            linkId: linkId
        )
        context.insert(pair.from)
        context.insert(pair.to)
        return true
    }

    private func ingestPendingAdd(_ add: WatchPendingAdd) {
        try? LocalSyncStore.appendPendingAdd(add)
        mergePendingFromWatch()
    }

    private func refreshWatchInstallState() {
        guard let session else {
            isWatchAppInstalled = false
            return
        }
        #if os(iOS)
        isWatchAppInstalled = session.isWatchAppInstalled
        isWatchReachable = session.isReachable
        #else
        isWatchAppInstalled = false
        #endif
    }

    private func pushContextIfWatchInstalled(_ snapshot: WatchSnapshot) {
        guard let session, session.activationState == .activated else { return }
        #if os(iOS)
        refreshWatchInstallState()
        guard session.isWatchAppInstalled else {
            if !loggedMissingWatchApp {
                loggedMissingWatchApp = true
                #if DEBUG
                print("PhoneWatchSync: Watch companion not on Watch yet — skipping WCSession. After AppForCheckMoney→iPhone Run (Build: Watch companion OK), open Watch app → Available Apps → CheckMoney.")
                #endif
            }
            return
        }
        #endif
        guard let data = try? JSONEncoder.iso8601.encode(snapshot) else { return }
        let payload: [String: Any] = [
            "snapshot": data.base64EncodedString(),
            "updatedAt": snapshot.updatedAt.timeIntervalSince1970,
        ]
        // Snapshot = latest-wins via applicationContext (not a transferUserInfo flood).
        try? session.updateApplicationContext(payload)
    }

    private func buildSnapshot(in context: ModelContext) throws -> WatchSnapshot {
        let cal = Calendar.current
        let now = Date.now
        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        // Month window only — full-ledger fetch was O(n) for every Watch push (audit WK3).
        let txs = try context.fetch(
            FetchDescriptor<MoneyTransaction>(
                predicate: #Predicate<MoneyTransaction> { $0.date >= monthStart },
                sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
            )
        )
        let cats = try context.fetch(
            FetchDescriptor<MoneyCategory>(sortBy: [SortDescriptor(\.sortOrder)])
        )
        let display = CurrencySettings.shared.displayCurrency
        let dayStart = cal.startOfDay(for: now)

        let settings = AppSettingsStore.shared
        let budgetCurrency = settings.budgetCurrency
        var income = 0.0
        var expense = 0.0
        var todayExpense = 0.0
        var todayExpenseBudget = 0.0
        var budgetSpent = 0.0
        for tx in txs {
            let converted = tx.amountIn(display)
            // Month cashflow matches phone Home: exclude goal/debt/transfer legs (V3-P1-5).
            if tx.date >= monthStart, !tx.isLedgerTransfer {
                if tx.type == .income { income += converted }
                else { expense += converted }
            }
            if tx.type == .expense, !tx.isLedgerTransfer, tx.date >= dayStart {
                todayExpense += converted
                if settings.budgetEnabled {
                    todayExpenseBudget += tx.amountIn(budgetCurrency)
                }
            }
            if settings.budgetEnabled, tx.type == .expense, !tx.isLedgerTransfer, tx.date >= monthStart {
                budgetSpent += tx.amountIn(budgetCurrency)
            }
        }

        let categoryDTOs: [SharedCategoryDTO] = cats.map { $0.asSharedDTO }
        let accountRows = (try? context.fetch(
            FetchDescriptor<MoneyAccount>(sortBy: [SortDescriptor(\.sortOrder)])
        )) ?? []
        let accountDTOs: [SharedAccountDTO] = accountRows
            .filter { !$0.isArchived }
            .map(\.asSharedDTO)

        let recent = Array(txs.prefix(12)).map { tx in
            SharedTransactionDTO(
                id: tx.id,
                amount: tx.amount,
                typeRaw: tx.typeRaw,
                categoryId: tx.categoryId,
                note: tx.note,
                date: tx.date,
                createdAt: tx.createdAt,
                sourceRaw: tx.sourceRaw,
                currencyRaw: tx.currencyRaw
            )
        }

        let languageCode: String = {
            if let code = settings.preferredLanguage.localizationCode { return code }
            return Locale.autoupdatingCurrent.language.languageCode?.identifier ?? "ru"
        }()

        return WatchSnapshot(
            updatedAt: .now,
            displayCurrencyRaw: display.rawValue,
            monthIncome: income,
            monthExpense: expense,
            todayExpense: todayExpense,
            categories: categoryDTOs.isEmpty ? SharedSeed.defaultExpenseCategories : categoryDTOs,
            recent: recent,
            bareRubleCurrencyRaw: CurrencySettings.shared.bareRubleCurrency == .rub
                ? SharedBareRubleCurrency.rub.rawValue
                : SharedBareRubleCurrency.byn.rawValue,
            learnedCategoryWeights: SharedCategoryLearning.exportWeights(),
            accounts: accountDTOs,
            budgetEnabled: settings.budgetEnabled,
            budgetAmount: settings.budgetAmount,
            budgetSpent: budgetSpent,
            budgetCurrencyRaw: budgetCurrency.rawValue,
            languageCode: SharedCategoryLocalization.normalizeLanguageCode(languageCode),
            todayExpenseBudget: settings.budgetEnabled ? todayExpenseBudget : todayExpense
        )
    }
}

extension PhoneWatchSync: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in
            refreshWatchInstallState()
            if activationState == .activated {
                pushSnapshot()
                mergePendingFromWatch()
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            refreshWatchInstallState()
            if session.isReachable {
                pushSnapshot()
                mergePendingFromWatch()
            }
        }
    }

    #if os(iOS)
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            let wasInstalled = isWatchAppInstalled
            refreshWatchInstallState()
            if isWatchAppInstalled {
                loggedMissingWatchApp = false
                if !wasInstalled {
                    pushSnapshot()
                }
            }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif

    /// Reply **immediately** — deferring `replyHandler` onto MainActor makes Watch
    /// `sendMessage` time out, so transfers never complete while the phone UI is busy.
    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let pendingB64 = message["pendingAdd"] as? String
        let wantsSnapshot = message["requestSnapshot"] as? Bool == true
        guard pendingB64 != nil || wantsSnapshot else {
            replyHandler(["ok": false])
            return
        }
        replyHandler(["ok": true])
        Task { @MainActor in
            PhoneWatchSync.shared.handleIncomingPendingAdd(pendingB64)
            if wantsSnapshot {
                PhoneWatchSync.shared.pushSnapshot()
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in
            PhoneWatchSync.shared.handleIncomingPendingAdd(message["pendingAdd"] as? String)
            if message["requestSnapshot"] as? Bool == true {
                PhoneWatchSync.shared.pushSnapshot()
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in
            PhoneWatchSync.shared.handleIncomingPendingAdd(applicationContext["pendingAdd"] as? String)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in
            // Primary Watch→phone path: transferUserInfo queues while phone is locked / backgrounded.
            PhoneWatchSync.shared.handleIncomingPendingAdd(userInfo["pendingAdd"] as? String)
        }
    }

    /// Call when iPhone becomes active so any disk-queued / late WCSession payloads merge.
    func refreshAfterForeground() {
        refreshWatchInstallState()
        mergePendingFromWatch()
        if isWatchAppInstalled {
            pushSnapshot()
        }
    }

    fileprivate func handleIncomingPendingAdd(_ b64: String?) {
        guard let b64,
              let data = Data(base64Encoded: b64),
              let add = try? JSONDecoder.iso8601.decode(WatchPendingAdd.self, from: data)
        else { return }
        #if DEBUG
        print("PhoneWatchSync: received Watch pendingAdd id=\(add.id) amount=\(add.amount)")
        #endif
        ingestPendingAdd(add)
    }
}

extension JSONEncoder {
    static let iso8601: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
}

extension JSONDecoder {
    static let iso8601: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
