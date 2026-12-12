import Foundation
import WatchConnectivity
import WidgetKit

/// Watch-side store: Documents cache + WatchConnectivity. Phone SwiftData is source of truth.
@MainActor
final class WatchStore: NSObject, ObservableObject {
    static let shared = WatchStore()

    @Published private(set) var snapshot: WatchSnapshot = .empty
    @Published private(set) var isReachable = false
    /// One line per saved draft, e.g. «−30 Продукты», «−15 Такси».
    @Published private(set) var lastSavedLines: [String] = []
    @Published var lastError: String?
    /// Set by Action Button / complication intent before Dictate view may be listening.
    @Published var pendingDictateLaunch = false

    private var session: WCSession?

    var lastSavedSummary: String? {
        lastSavedLines.isEmpty ? nil : lastSavedLines.joined(separator: "\n")
    }

    /// Watch UI language: `ru` / `be` / `en` (same source as WatchL10n).
    static var uiLanguageCode: String {
        switch WatchL10n.lang {
        case .ru: return "ru"
        case .be: return "be"
        case .en: return "en"
        }
    }

    private override init() {
        super.init()
        reloadFromDisk()
        activateSession()
    }

    func reloadFromDisk() {
        if let snap = LocalSyncStore.readSnapshot() {
            snapshot = snap
            SharedBareRubleCurrency.applySynced(snap.bareRubleCurrencyRaw)
            SharedCategoryLearning.replaceAll(snap.learnedCategoryWeights)
            WatchL10n.applySyncedLanguageCode(snap.languageCode)
        } else if snapshot.categories.isEmpty {
            snapshot = .empty
        }
    }

    func requestRefresh() {
        reloadFromDisk()
        guard let session, session.activationState == .activated else { return }
        if session.isReachable {
            session.sendMessage(["requestSnapshot": true], replyHandler: { [weak self] _ in
                Task { @MainActor in self?.reloadFromDisk() }
            }, errorHandler: { _ in })
        }
    }

    /// Persist one or more voice drafts locally and push each to the phone (unique id per row).
    @discardableResult
    func saveDrafts(_ drafts: [SharedVoiceDraft], defaultCurrency: SharedCurrencyCode) -> Int {
        var savedCount = 0
        var summaryParts: [String] = []
        let languageCode = WatchStore.uiLanguageCode

        for draft in drafts {
            guard let amount = draft.amount, amount > 0, amount.isFinite else { continue }
            let typeRaw = draft.typeRaw ?? "expense"
            let categoryId = draft.categoryId
                ?? snapshot.categories.first { $0.matchesType(typeRaw) }?.id
                ?? "other-expense"
            let currencyRaw = draft.currencyRaw ?? defaultCurrency.rawValue
            let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let txDate = draft.resolvedTransactionDate()
            let accountId = draft.accountId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let pending = WatchPendingAdd(
                amount: amount,
                categoryId: categoryId,
                note: note.isEmpty ? nil : note,
                currencyRaw: currencyRaw,
                typeRaw: typeRaw,
                date: txDate,
                createdAt: .now,
                accountId: accountId
            )
            applyPendingLocally(pending)
            sendPendingToPhone(pending)

            summaryParts.append(
                WatchExpenseLine.format(
                    amount: amount,
                    typeRaw: typeRaw,
                    currencyRaw: currencyRaw,
                    defaultCurrency: defaultCurrency,
                    categoryId: categoryId,
                    note: note,
                    categories: snapshot.categories,
                    languageCode: languageCode
                )
            )
            savedCount += 1
        }

        if savedCount == 0 {
            lastError = "no-amount"
            lastSavedLines = []
            return 0
        }
        lastSavedLines = summaryParts
        lastError = nil
        WidgetCenter.shared.reloadAllTimelines()
        return savedCount
    }

    /// Convenience for a single draft (legacy call sites).
    func saveFromVoice(_ draft: SharedVoiceDraft, defaultCurrency: SharedCurrencyCode) {
        _ = saveDrafts([draft], defaultCurrency: defaultCurrency)
    }

    private func applyPendingLocally(_ pending: WatchPendingAdd) {
        do {
            try LocalSyncStore.appendPendingAdd(pending)

            var snap = snapshot
            if snap.recent.contains(where: { $0.id == pending.id }) {
                snapshot = snap
                return
            }
            let dto = SharedTransactionDTO(
                id: pending.id,
                amount: pending.amount,
                typeRaw: pending.typeRaw,
                categoryId: pending.categoryId,
                note: pending.note,
                date: pending.date,
                createdAt: pending.createdAt,
                sourceRaw: "voice",
                currencyRaw: pending.currencyRaw
            )
            snap.recent.insert(dto, at: 0)
            if snap.recent.count > 20 { snap.recent = Array(snap.recent.prefix(20)) }
            // Optimistic totals only when the txn currency matches the field currency
            // (Watch has no FX table). Phone snapshot corrects everything after merge.
            let pendingCurrency = pending.currencyRaw
            if pending.typeRaw == "income" {
                if pendingCurrency == snap.displayCurrencyRaw {
                    snap.monthIncome += pending.amount
                }
            } else {
                if pendingCurrency == snap.displayCurrencyRaw {
                    snap.todayExpense += pending.amount
                    snap.monthExpense += pending.amount
                }
                if pendingCurrency == snap.budgetCurrencyRaw {
                    snap.todayExpenseBudget += pending.amount
                    snap.budgetSpent += pending.amount
                }
            }
            snap.updatedAt = .now
            snapshot = snap
            try LocalSyncStore.writeSnapshot(snap)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func sendPendingToPhone(_ pending: WatchPendingAdd) {
        guard let session else {
            #if DEBUG
            print("WatchStore: no WCSession — pending kept local only")
            #endif
            return
        }
        guard let data = try? JSONEncoder.iso8601.encode(pending) else { return }
        let payload: [String: Any] = ["pendingAdd": data.base64EncodedString()]

        // Background-safe queue (phone locked / app not foreground). Do NOT put pending
        // adds in applicationContext — latest-wins and races phone→watch snapshots.
        session.transferUserInfo(payload)

        guard session.activationState == .activated else {
            #if DEBUG
            print("WatchStore: WCSession not activated yet — transferUserInfo queued")
            #endif
            return
        }

        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: { _ in
                    #if DEBUG
                    print("WatchStore: sendMessage pendingAdd delivered id=\(pending.id)")
                    #endif
                },
                errorHandler: { error in
                    #if DEBUG
                    print("WatchStore: sendMessage failed (\(error.localizedDescription)); transferUserInfo already queued")
                    #endif
                }
            )
        }
    }

    private func activateSession() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        self.session = session
    }

    private func applySnapshotData(_ b64: String) {
        guard let data = Data(base64Encoded: b64),
              let snap = try? JSONDecoder.iso8601.decode(WatchSnapshot.self, from: data)
        else { return }
        snapshot = snap
        SharedBareRubleCurrency.applySynced(snap.bareRubleCurrencyRaw)
        SharedCategoryLearning.replaceAll(snap.learnedCategoryWeights)
        WatchL10n.applySyncedLanguageCode(snap.languageCode)
        try? LocalSyncStore.writeSnapshot(snap)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Consume a pending Action Button / complication dictate launch.
    @discardableResult
    func consumeDictateLaunch() -> Bool {
        let fromDefaults = WatchQuickAction.consume() == .dictate
        let fromFlag = pendingDictateLaunch
        pendingDictateLaunch = false
        return fromDefaults || fromFlag
    }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in
            isReachable = session.isReachable
            reloadFromDisk()
            if activationState == .activated {
                requestRefresh()
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            isReachable = session.isReachable
            if session.isReachable { requestRefresh() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in
            if let b64 = applicationContext["snapshot"] as? String {
                applySnapshotData(b64)
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in
            if let b64 = userInfo["snapshot"] as? String {
                applySnapshotData(b64)
            }
        }
    }
}

/// Shared Watch line formatter: «−30 Продукты» (amount first, then note/category).
enum WatchExpenseLine {
    static func format(
        amount: Double,
        typeRaw: String,
        currencyRaw: String?,
        defaultCurrency: SharedCurrencyCode,
        categoryId: String?,
        note: String?,
        categories: [SharedCategoryDTO],
        languageCode: String
    ) -> String {
        let code = SharedCurrencyCode(rawValue: currencyRaw ?? defaultCurrency.rawValue)
            ?? defaultCurrency
        let sign = typeRaw == "income" ? "+" : "−"
        let money = SharedMoneyFormat.currency(amount, code: code)
        let label = displayLabel(
            categoryId: categoryId,
            note: note,
            categories: categories,
            languageCode: languageCode
        )
        if label.isEmpty { return "\(sign)\(money)" }
        return "\(sign)\(money) \(label)"
    }

    static func format(tx: SharedTransactionDTO, categories: [SharedCategoryDTO], isRussian: Bool) -> String {
        format(
            tx: tx,
            categories: categories,
            languageCode: isRussian ? "ru" : "en"
        )
    }

    static func format(tx: SharedTransactionDTO, categories: [SharedCategoryDTO], languageCode: String) -> String {
        format(
            amount: tx.amount,
            typeRaw: tx.typeRaw,
            currencyRaw: tx.currencyRaw,
            defaultCurrency: tx.currency,
            categoryId: tx.categoryId,
            note: tx.note,
            categories: categories,
            languageCode: languageCode
        )
    }

    /// Prefer spoken object/note («продукты») over generic category title when it is specific.
    static func displayLabel(
        categoryId: String?,
        note: String?,
        categories: [SharedCategoryDTO],
        languageCode: String
    ) -> String {
        let trimmedNote = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let catName = categories.first { $0.id == categoryId }?.displayName(languageCode: languageCode) ?? ""
        if !trimmedNote.isEmpty {
            // Capitalize first letter for glance rows.
            let first = trimmedNote.prefix(1).uppercased()
            let rest = trimmedNote.dropFirst()
            return first + rest
        }
        return catName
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
