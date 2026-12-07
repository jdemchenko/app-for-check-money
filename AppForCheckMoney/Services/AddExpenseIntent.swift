import AppIntents
import SwiftData
import Foundation

/// Siri / Shortcuts: add an expense without opening the full UI.
///
/// App Intents / App Shortcuts do **not** need the SiriKit entitlement
/// (`com.apple.developer.siri`). That capability is unavailable on Personal Team
/// and must stay out of the entitlements file.
struct AddExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = .init(
        "intent.add.title",
        defaultValue: "Add expense"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "intent.add.description",
            defaultValue: "Log a CheckMoney expense by amount and optional note."
        ))
    }

    static var isDiscoverable: Bool { true }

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
    static var title: LocalizedStringResource = .init(
        "intent.record.title",
        defaultValue: "Record expense"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "intent.record.description",
            defaultValue: "Silently log an Apple Pay / Wallet expense (amount, currency, merchant, account)."
        ))
    }

    static var isDiscoverable: Bool { true }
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
    static var title: LocalizedStringResource = .init(
        "intent.logText.title",
        defaultValue: "Log from text"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "intent.logText.description",
            defaultValue: "Parse a phrase like “coffee 5” and save or open a draft."
        ))
    }

    static var isDiscoverable: Bool { true }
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

/// Opens CheckMoney into voice / dictation mode (App Shortcut + Shortcuts / Action Button).
///
/// Lives in the **app** target (not only the widget) so App Shortcuts metadata
/// is extracted into the main `.app` bundle. Same quick-action store as the widget mic.
struct OpenVoiceExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = .init(
        "intent.voice.title",
        defaultValue: "Voice expense"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "intent.voice.description",
            defaultValue: "Open CheckMoney and start voice expense entry."
        ))
    }

    static var isDiscoverable: Bool { true }
    static var openAppWhenRun: Bool { true }

    static var parameterSummary: some ParameterSummary {
        Summary("Start voice expense entry")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        SharedWidgetQuickActionStore.save(.voice)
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

/// Siri / Spotlight App Shortcuts — must compile into the **main app** target.
///
/// - Phrases in Swift are development-language (en) only and **must** include
///   `\(.applicationName)`.
/// - Localized / extra utterances: `AppShortcuts.xcstrings` (`${applicationName}`).
/// - No `com.apple.developer.siri` entitlement (SiriKit). App Shortcuts use App Intents.
/// - `RecordExpenseIntent` stays discoverable for Apple Pay automations but is not
///   an App Shortcut (structured params; phrase conflict with “запиши трату”).
struct CheckMoneyShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .teal }

    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        // First shortcut surfaces in Spotlight for the app name.
        AppShortcut(
            intent: OpenVoiceExpenseIntent(),
            phrases: [
                "Voice entry in \(.applicationName)",
                "Dictate expense in \(.applicationName)",
                "Start voice input in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource(
                "intent.voice.title",
                defaultValue: "Voice expense",
                table: "AppShortcuts"
            ),
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: AddExpenseIntent(),
            phrases: [
                "Add expense in \(.applicationName)",
                "Log expense in \(.applicationName)",
                "Record a spend in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource(
                "intent.add.title",
                defaultValue: "Add expense",
                table: "AppShortcuts"
            ),
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: LogExpenseFromTextIntent(),
            phrases: [
                "Log spending in \(.applicationName)",
                "Log expense from text in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource(
                "intent.logText.title",
                defaultValue: "Log from text",
                table: "AppShortcuts"
            ),
            systemImageName: "text.badge.plus"
        )
    }
}
