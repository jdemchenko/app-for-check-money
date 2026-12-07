import AppIntents
import SwiftData
import Foundation

/// Siri / Shortcuts: add an expense without opening the full UI (no paid team needed).
struct AddExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "Add expense"
    static var description: IntentDescription {
        IntentDescription("Log a CheckMoney expense by amount and optional note.")
    }

    /// Keep Shortcuts/Siri able to run without bringing the UI forward.
    static var openAppWhenRun: Bool { false }

    /// Required — Siri must prompt when the phrase has no amount.
    @Parameter(title: "Amount", requestValueDialog: IntentDialog("What amount?"))
    var amount: Double

    @Parameter(title: "Note", default: "")
    var note: String

    @Parameter(title: "Spoken text", default: "")
    var spokenText: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$amount) expense") {
            \.$note
            \.$spokenText
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount > 0 else {
            throw AddExpenseIntentError.invalidAmount
        }
        guard await AppLockService.authorizeWriteIfNeeded() else {
            throw AddExpenseIntentError.locked
        }

        let container = try DataStore.makeContainer()
        let context = ModelContext(container)
        SeedData.ensureDefaults(in: context)
        SeedData.ensureLedgerDefaults(in: context)

        let categories = (try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? []
        let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []
        let entryCurrency = CurrencySettings.shared.entryCurrency

        var categoryId: String?
        var resolvedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var currency = entryCurrency
        var type: TransactionType = .expense
        var accountId = AccountCatalog.primaryId(in: accounts)

        let speech = spokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !speech.isEmpty {
            let draft = VoiceParser.parse(
                rawText: speech,
                categories: categories,
                accounts: accounts
            )
            categoryId = draft.categoryId
            if resolvedNote.isEmpty { resolvedNote = draft.note }
            if let c = draft.currency { currency = c }
            type = draft.type ?? .expense
            if let named = draft.accountId { accountId = named }
        } else if !resolvedNote.isEmpty {
            let matched = CategoryMatcher.autoAssign(
                text: resolvedNote,
                categories: categories,
                preferredType: .expense
            )
            categoryId = matched?.id
        }

        if categoryId == nil {
            categoryId = CategoryMatcher.categories(for: .expense, in: categories).first?.id
                ?? categories.first?.id
        }
        guard let categoryId else {
            throw AddExpenseIntentError.noCategory
        }

        let tx = MoneyTransaction(
            amount: (amount * 100).rounded() / 100,
            type: type,
            categoryId: categoryId,
            note: resolvedNote.isEmpty ? nil : resolvedNote,
            date: .now,
            source: speech.isEmpty ? .manual : .voice,
            currency: currency,
            accountId: accountId
        )
        context.insert(tx)
        try context.save()

        if type == .expense {
            await AccountLimitService.evaluateAccountId(accountId, in: context)
        }
        republishWidgetSnapshot(context: context)

        // Donate so Siri Suggestions / Shortcuts can resurface the action (no paid entitlement).
        let activity = NSUserActivity(activityType: "com.checkmoney.addExpense")
        activity.title = "Add expense"
        activity.isEligibleForSearch = true
        activity.isEligibleForPrediction = true
        activity.suggestedInvocationPhrase = "Add expense in CheckMoney"
        activity.becomeCurrent()

        let label = MoneyFormat.plainCurrency(tx.amount, code: currency)
        return .result(dialog: IntentDialog(stringLiteral: label))
    }
}

/// Currency choices for Shortcuts / Wallet Transaction automation (BYN-first).
enum IntentAppCurrency: String, AppEnum {
    case byn
    case rub
    case usd
    case eur
    case gbp

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Currency")

    static var caseDisplayRepresentations: [IntentAppCurrency: DisplayRepresentation] = [
        .byn: "BYN",
        .rub: "RUB",
        .usd: "USD",
        .eur: "EUR",
        .gbp: "GBP",
    ]

    var appCurrency: AppCurrency {
        AppCurrency.parse(rawValue)
    }

    static func parse(_ raw: String?) -> IntentAppCurrency {
        guard let raw else { return .byn }
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let match = IntentAppCurrency(rawValue: code) { return match }
        switch code {
        case "br", "byn", "бел", "белруб": return .byn
        case "₽", "rub", "рф", "руб рф": return .rub
        case "$", "usd", "dollar", "dollars": return .usd
        case "€", "eur", "euro": return .eur
        case "£", "gbp", "pound": return .gbp
        default: return .byn
        }
    }
}

/// Silent “record expense” for Apple Pay / Wallet Shortcuts Transaction automation.
/// Merchant text goes through the same CategoryMatcher as voice; account defaults to cash BYN.
///
/// Duplicate policy: if the same amount + currency + merchant was already saved
/// (voice or Apple Pay) within the last 5 minutes, skip a second insert and return success.
/// Keeps the first row; no confirm UI.
struct RecordExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "Record expense"
    static var description: IntentDescription {
        IntentDescription(
            "Silently log an Apple Pay / Wallet expense (amount, currency, merchant, account)."
        )
    }

    static var openAppWhenRun: Bool { false }

    /// Soft-dedupe window shared with a possible voice entry of the same payment.
    static let duplicateWindowSeconds: TimeInterval = 5 * 60

    /// Required for Shortcuts automations; Siri prompts when invoked without amount.
    @Parameter(title: "Amount", requestValueDialog: IntentDialog("What amount?"))
    var amount: Double

    @Parameter(title: "Currency", default: .byn)
    var currency: IntentAppCurrency

    @Parameter(title: "Merchant", default: "")
    var merchant: String

    /// Account id; empty → primary cash BYN (`account-cash-byn`).
    @Parameter(title: "Account", default: "")
    var account: String

    static var parameterSummary: some ParameterSummary {
        Summary("Record \(\.$amount) \(\.$currency) at \(\.$merchant)") {
            \.$account
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount > 0 else {
            throw AddExpenseIntentError.invalidAmount
        }
        guard await AppLockService.authorizeWriteIfNeeded() else {
            throw AddExpenseIntentError.locked
        }

        let container = try DataStore.makeContainer()
        let context = ModelContext(container)
        SeedData.ensureDefaults(in: context)
        SeedData.ensureLedgerDefaults(in: context)

        let categories = (try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? []
        let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []

        let roundedAmount = (amount * 100).rounded() / 100
        let appCurrency = currency.appCurrency
        let merchantNote = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let accountId = resolveAccountId(account, accounts: accounts)

        if let existing = Self.findDuplicate(
            in: context,
            amount: roundedAmount,
            currency: appCurrency,
            merchant: merchantNote,
            within: Self.duplicateWindowSeconds
        ) {
            let label = MoneyFormat.plainCurrency(existing.amount, code: existing.currency)
            return .result(
                dialog: IntentDialog(stringLiteral: label)
            )
        }

        var categoryId = CategoryMatcher.autoAssign(
            text: merchantNote,
            categories: categories,
            preferredType: .expense
        )?.id

        if categoryId == nil {
            categoryId = CategoryMatcher.categories(for: .expense, in: categories).first?.id
                ?? categories.first?.id
        }
        guard let categoryId else {
            throw AddExpenseIntentError.noCategory
        }

        let tx = MoneyTransaction(
            amount: roundedAmount,
            type: .expense,
            categoryId: categoryId,
            note: merchantNote.isEmpty ? nil : merchantNote,
            date: .now,
            source: .applePay,
            currency: appCurrency,
            paymentMethod: .card,
            accountId: accountId
        )
        context.insert(tx)
        try context.save()

        await AccountLimitService.evaluateAccountId(accountId, in: context)
        republishWidgetSnapshot(context: context)

        let activity = NSUserActivity(activityType: "com.checkmoney.recordExpense")
        activity.title = "Record expense"
        activity.isEligibleForSearch = true
        activity.isEligibleForPrediction = true
        activity.suggestedInvocationPhrase = "Record expense in CheckMoney"
        activity.becomeCurrent()

        let label = MoneyFormat.plainCurrency(tx.amount, code: appCurrency)
        return .result(dialog: IntentDialog(stringLiteral: label))
    }

    private func resolveAccountId(_ raw: String, accounts: [MoneyAccount]) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return AccountCatalog.primaryId(in: accounts) }
        if accounts.contains(where: { $0.id == trimmed && !$0.isArchived }) {
            return trimmed
        }
        if let byName = accounts.first(where: {
            !$0.isArchived
                && TextNormalizer.normalize($0.name) == TextNormalizer.normalize(trimmed)
        }) {
            return byName.id
        }
        return AccountCatalog.primaryId(in: accounts)
    }

    /// Same payment already logged (voice or Apple Pay) within the window → keep first, skip insert.
    static func findDuplicate(
        in context: ModelContext,
        amount: Double,
        currency: AppCurrency,
        merchant: String,
        within window: TimeInterval,
        now: Date = .now
    ) -> MoneyTransaction? {
        let cutoff = now.addingTimeInterval(-window)
        let descriptor = FetchDescriptor<MoneyTransaction>(
            predicate: #Predicate<MoneyTransaction> { tx in
                tx.date >= cutoff && tx.typeRaw == "expense"
            },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        let recent = (try? context.fetch(descriptor)) ?? []
        let merchantNorm = TextNormalizer.normalize(merchant)
        return recent.first { tx in
            abs(tx.amount - amount) < 0.005
                && tx.currency == currency
                && TextNormalizer.normalize(tx.note ?? "") == merchantNorm
        }
    }
}

enum AddExpenseIntentError: Error, CustomLocalizedStringResourceConvertible {
    case invalidAmount
    case noCategory
    case locked

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .invalidAmount: return "Amount must be greater than zero"
        case .noCategory: return "No expense category available"
        case .locked: return "Unlock CheckMoney to add an expense"
        }
    }
}

/// Log from free-form text (Shortcuts Share Sheet → this intent).
struct LogExpenseFromTextIntent: AppIntent {
    static var title: LocalizedStringResource = "Log expense from text"
    static var description: IntentDescription {
        IntentDescription("Parse a phrase like “coffee 5” and save or open a draft.")
    }

    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Text", requestValueDialog: IntentDialog("What should I log?"))
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard await AppLockService.authorizeWriteIfNeeded() else {
            throw AddExpenseIntentError.locked
        }
        IncomingDraftStore.shared.offer(text)
        return .result()
    }
}

@MainActor
private func republishWidgetSnapshot(context: ModelContext) {
    let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []
    let txs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
    WidgetSnapshotStore.publish(
        transactions: txs,
        displayCurrency: CurrencySettings.shared.displayCurrency,
        settings: AppSettingsStore.shared,
        accounts: accounts
    )
}

/// Siri / Spotlight App Shortcuts.
///
/// Phrases in Swift are development-language (en) only and **must** include
/// `\(.applicationName)`. Russian (and any other) utterances live in
/// `*.lproj/AppShortcuts.strings` with `${applicationName}` — mixing Cyrillic
/// into this array does not localize Siri for ru.
///
/// `RecordExpenseIntent` stays an App Intent for Apple Pay / Shortcuts
/// automations but is intentionally **not** an App Shortcut (its Siri phrases
/// collided with “запиши трату” voice expectations and need structured params).
struct CheckMoneyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddExpenseIntent(),
            phrases: [
                "Add expense in \(.applicationName)",
                "Log expense in \(.applicationName)",
                "Record a spend in \(.applicationName)",
            ],
            shortTitle: "Add expense",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: WidgetOpenVoiceIntent(),
            phrases: [
                "Voice entry in \(.applicationName)",
                "Dictate expense in \(.applicationName)",
                "Start voice input in \(.applicationName)",
            ],
            shortTitle: "Voice expense",
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: LogExpenseFromTextIntent(),
            phrases: [
                "Log spending in \(.applicationName)",
                "Log expense from text in \(.applicationName)",
            ],
            shortTitle: "Log from text",
            systemImageName: "text.badge.plus"
        )
    }
}
