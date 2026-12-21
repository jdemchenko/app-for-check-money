import AppIntents
import SwiftData
import Foundation
import UserNotifications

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
        let entryCurrency = CurrencySettings.readEntryCurrency()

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

    /// App entry currency when Wallet / Shortcuts omit a code (not a hard BYN).
    /// Reads UserDefaults — safe from nonisolated App Intent parameter parsing.
    static func appDefault() -> IntentAppCurrency {
        let code = CurrencySettings.readEntryCurrency().rawValue.lowercased()
        return IntentAppCurrency(rawValue: code) ?? .byn
    }

    static func parse(_ raw: String?) -> IntentAppCurrency {
        guard let raw else { return appDefault() }
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if code.isEmpty { return appDefault() }
        if let match = IntentAppCurrency(rawValue: code) { return match }
        switch code {
        case "br", "byn", "бел", "белруб": return .byn
        case "₽", "rub", "рф", "руб рф": return .rub
        case "$", "usd", "dollar", "dollars": return .usd
        case "€", "eur", "euro": return .eur
        case "£", "gbp", "pound": return .gbp
        default: return appDefault()
        }
    }
}

/// Silent “record expense” for Apple Pay / Wallet Shortcuts Transaction automation.
/// Merchant text goes through the same CategoryMatcher as voice; card/account defaults to primary.
///
/// Amount / currency / merchant / card are **String** so Shortcuts can bind Wallet Transaction
/// variables (Amount often arrives as `"17,00 Br"` / `"$3.00"`, not a bare Double).
/// `requestValueDialog` is only used as a last-resort fallback when the mapped value is empty
/// or unparseable - not when the automation already passed Transaction fields.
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
            defaultValue: "Silently log an Apple Pay / Wallet expense (amount, currency, merchant, card)."
        ))
    }

    static var isDiscoverable: Bool { true }
    static var openAppWhenRun: Bool { false }

    /// Soft-dedupe window shared with a possible voice entry of the same payment.
    static let duplicateWindowSeconds: TimeInterval = 5 * 60

    /// Wallet Transaction → Amount (accepts currency text). Empty → ask once.
    @Parameter(
        title: "Amount",
        default: "",
        requestValueDialog: IntentDialog("What amount?")
    )
    var amount: String

    /// Wallet Transaction → Amount → Currency Code (or ISO / `Br`). Empty → app entry currency.
    @Parameter(title: "Currency", default: "")
    var currency: String

    /// Wallet Transaction → Merchant.
    @Parameter(title: "Merchant", default: "")
    var merchant: String

    /// Wallet Transaction → Card or Pass (optional). Empty → primary account.
    /// Property name stays `account` so existing shortcuts keep working.
    @Parameter(title: "Card", default: "")
    var account: String

    /// Transaction date if the automation passes one. Empty → now.
    @Parameter(title: "Date")
    var date: Date?

    /// Unlabeled summary slots get Transaction variables dropped in order, so every
    /// visible slot must have an obvious Transaction counterpart. Currency is optional
    /// (inferred from Amount text, then entry currency) and stays in the expanded section.
    static var parameterSummary: some ParameterSummary {
        Summary("Record \(\.$amount) at \(\.$merchant) with \(\.$account)") {
            \.$currency
            \.$date
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let resolved = try await resolveAmountAndCurrency()
        guard await AppLockService.authorizeWriteIfNeeded() else {
            throw AddExpenseIntentError.locked
        }

        let container = try DataStore.makeContainer()
        let context = ModelContext(container)
        SeedData.ensureDefaults(in: context)
        SeedData.ensureLedgerDefaults(in: context)

        let categories = (try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? []
        let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []

        let roundedAmount = resolved.amount
        let appCurrency = resolved.currency.appCurrency
        let party = IntentTransactionParsing.resolveParty(
            merchant: merchant,
            misplaced: resolved.currencyFieldWasText ? [currency] : [],
            card: account,
            accountNames: accounts.filter { !$0.isArchived }.map(\.name)
        )
        let merchantNote = party.merchant
        let accountId = resolveAccountId(party.card, accounts: accounts)
        let txDate = IntentTransactionParsing.resolveDate(date)

        if let existing = Self.findDuplicate(
            in: context,
            amount: roundedAmount,
            currency: appCurrency,
            merchant: merchantNote,
            accountId: accountId,
            within: Self.duplicateWindowSeconds
        ) {
            let label = MoneyFormat.plainCurrency(existing.amount, code: existing.currency)
            return .result(
                dialog: IntentDialog(stringLiteral: label)
            )
        }

        let expenseCategories = CategoryMatcher.categories(for: .expense, in: categories)
        var categoryId: String? = merchantNote.isEmpty ? nil : MerchantCategoryRules.categoryId(
            for: merchantNote,
            validIds: Set(expenseCategories.map(\.id))
        )
        if categoryId == nil, IntentTransactionParsing.isGroceryMerchant(merchantNote) {
            categoryId = IntentTransactionParsing.groceryCategoryId(in: expenseCategories.map { cat in
                var names = [cat.displayName(), cat.nameRu, cat.nameEn]
                if let key = cat.effectiveSeedKey,
                   let be = SharedCategoryLocalization.name(seedKey: key, languageCode: "be") {
                    names.append(be)
                }
                return (id: cat.id, names: names)
            })
        }
        if categoryId == nil, !merchantNote.isEmpty {
            categoryId = CategoryMatcher.autoAssign(
                text: merchantNote,
                categories: categories,
                preferredType: .expense
            )?.id
        }
        if categoryId == nil {
            categoryId = expenseCategories.first {
                $0.id == IntentTransactionParsing.fallbackExpenseCategoryId
            }?.id
                ?? expenseCategories.min { $0.sortOrder < $1.sortOrder }?.id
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
            date: txDate,
            source: .applePay,
            currency: appCurrency,
            paymentMethod: .card,
            accountId: accountId
        )
        context.insert(tx)
        try context.save()

        if !merchantNote.isEmpty {
            SharedCategoryLearning.rememberObservation(
                text: merchantNote,
                categoryId: categoryId
            )
        }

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

    /// Bind Wallet / Shortcuts text; ask only when empty or unparseable.
    private func resolveAmountAndCurrency() async throws -> (
        amount: Double,
        currency: IntentAppCurrency,
        currencyFieldWasText: Bool
    ) {
        var amountRaw = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        if amountRaw.isEmpty {
            amountRaw = try await $amount.requestValue()
            amountRaw = amountRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var parsed = IntentTransactionParsing.parseAmount(amountRaw)
        if parsed.map({ $0.value > 0 }) != true {
            amountRaw = try await $amount.requestValue()
            amountRaw = amountRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            parsed = IntentTransactionParsing.parseAmount(amountRaw)
        }
        guard let parsed, parsed.value > 0 else {
            throw AddExpenseIntentError.invalidAmount
        }

        let currencyRaw = currency.trimmingCharacters(in: .whitespacesAndNewlines)
        let fieldIsText = IntentTransactionParsing.currencyFieldHoldsText(currencyRaw)
        let fromField = fieldIsText ? nil : IntentTransactionParsing.normalizeCurrencyCode(currencyRaw)
        let fromAmount = parsed.currencyHint
        let fromText = fieldIsText ? IntentTransactionParsing.detectCurrencyCode(in: currencyRaw) : nil
        let resolved = IntentAppCurrency.parse(fromField ?? fromAmount ?? fromText)
        return (parsed.value, resolved, fieldIsText)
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
        // Card or Pass display name may include last digits / network - try contains match.
        let needle = TextNormalizer.normalize(trimmed)
        if !needle.isEmpty,
           let loose = accounts.first(where: {
               !$0.isArchived && TextNormalizer.normalize($0.name).contains(needle)
           }) {
            return loose.id
        }
        if !needle.isEmpty,
           let reverse = accounts.first(where: {
               !$0.isArchived && needle.contains(TextNormalizer.normalize($0.name))
           }) {
            return reverse.id
        }
        return AccountCatalog.primaryId(in: accounts)
    }

    /// Same payment already logged (voice or Apple Pay) within the window → keep first, skip insert.
    /// Requires amount + currency + account + non-empty merchant note (matches LedgerDeduper).
    static func findDuplicate(
        in context: ModelContext,
        amount: Double,
        currency: AppCurrency,
        merchant: String,
        accountId: String,
        within window: TimeInterval,
        now: Date = .now
    ) -> MoneyTransaction? {
        let merchantNorm = TextNormalizer.normalize(merchant)
        guard !merchantNorm.isEmpty else { return nil }
        let cutoff = now.addingTimeInterval(-window)
        let descriptor = FetchDescriptor<MoneyTransaction>(
            predicate: #Predicate<MoneyTransaction> { tx in
                tx.date >= cutoff && tx.typeRaw == "expense"
            },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        let recent = (try? context.fetch(descriptor)) ?? []
        let resolvedAccount = LedgerDeduper.resolvedAccountId(accountId)
        return recent.first { tx in
            LedgerDeduper.isSoftPaymentDuplicate(
                tx,
                amount: amount,
                currencyRaw: currency.rawValue,
                accountId: resolvedAccount,
                noteNorm: merchantNorm,
                incomingSourceRaw: EntrySource.applePay.rawValue
            )
        }
    }
}

enum AddExpenseIntentError: Error, CustomLocalizedStringResourceConvertible {
    case invalidAmount
    case noCategory
    case locked
    case emptyPhrase
    case parseFailed

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .invalidAmount:
            return LocalizedStringResource(
                "intent.error.invalidAmount",
                defaultValue: "Amount must be greater than zero"
            )
        case .noCategory:
            return LocalizedStringResource(
                "intent.error.noCategory",
                defaultValue: "No expense category available"
            )
        case .locked:
            return LocalizedStringResource(
                "intent.error.locked",
                defaultValue: "Unlock CheckMoney to add an expense"
            )
        case .emptyPhrase:
            return LocalizedStringResource(
                "intent.error.emptyPhrase",
                defaultValue: "Say what to log, for example coffee 5"
            )
        case .parseFailed:
            return LocalizedStringResource(
                "intent.error.parseFailed",
                defaultValue: "Could not find an amount in that phrase"
            )
        }
    }
}

/// Expense categories as AppEntity so App Shortcut phrases may interpolate them
/// (Apple allows `\(.applicationName)` + AppEntity/AppEnum only — not free Double/String).
struct ExpenseCategoryEntity: AppEntity, Hashable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("intent.category.type", defaultValue: "Category")
    )
    static var defaultQuery = ExpenseCategoryEntityQuery()

    var id: String
    var title: String
    var synonyms: [String]

    var displayRepresentation: DisplayRepresentation {
        // Synonyms stay on the entity for EntityStringQuery matching; title is enough for Siri UI.
        DisplayRepresentation(title: "\(title)")
    }

    /// Seed expense banks — stable ids + spoken synonyms for Siri matching.
    static func seedExpenseEntities() -> [ExpenseCategoryEntity] {
        SeedData.synonymBanks
            .filter { $0.kind == .expense }
            .map { bank in
                var names = [bank.nameRu, bank.nameEn] + bank.keywords
                if let be = SharedCategoryLocalization.name(seedKey: bank.id, languageCode: "be") {
                    names.append(be)
                }
                var seen = Set<String>()
                let synonyms = names
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .filter { seen.insert($0.lowercased()).inserted }
                    // Cap synonyms — Siri indexing cost; keep short spoken labels first.
                    .prefix(24)
                let lang = L10n.resolvedLanguageCode()
                let title = SharedCategoryLocalization.name(seedKey: bank.id, languageCode: lang)
                    ?? (lang == "ru" || lang == "be" ? bank.nameRu : bank.nameEn)
                return ExpenseCategoryEntity(
                    id: bank.id,
                    title: title.isEmpty ? bank.nameEn : title,
                    synonyms: Array(synonyms)
                )
            }
    }
}

struct ExpenseCategoryEntityQuery: EntityStringQuery {
    func entities(for identifiers: [ExpenseCategoryEntity.ID]) async throws -> [ExpenseCategoryEntity] {
        let all = ExpenseCategoryEntity.seedExpenseEntities()
        return identifiers.compactMap { id in all.first(where: { $0.id == id }) }
    }

    func entities(matching string: String) async throws -> [ExpenseCategoryEntity] {
        let needle = TextNormalizer.normalize(string)
        guard !needle.isEmpty else { return try await suggestedEntities() }
        return ExpenseCategoryEntity.seedExpenseEntities().filter { entity in
            let hay = ([entity.title] + entity.synonyms).map(TextNormalizer.normalize)
            return hay.contains { !$0.isEmpty && ($0 == needle || $0.contains(needle) || needle.contains($0)) }
        }
    }

    func suggestedEntities() async throws -> [ExpenseCategoryEntity] {
        ExpenseCategoryEntity.seedExpenseEntities()
    }
}

/// Shared SwiftData writer for free-form Siri / Shortcuts phrases (no App Groups needed).
@MainActor
enum SpokenExpenseWriter {
    struct SavedLine: Sendable {
        let summary: String
    }

    struct ResolvedRow: Sendable {
        let amount: Double
        let type: TransactionType
        let categoryId: String
        let categoryName: String
        let note: String?
        let currency: AppCurrency
        let accountId: String
        let date: Date
        let summary: String
    }

    /// Parse-only preview for Siri confirmation dialogs.
    static func preview(phrase: String) async throws -> [ResolvedRow] {
        try await resolve(phrase: phrase)
    }

    /// Parses `phrase` with the voice NLP stack and inserts rows into the on-device ledger.
    static func save(phrase: String) async throws -> [SavedLine] {
        let rows = try await resolve(phrase: phrase)
        guard await AppLockService.authorizeWriteIfNeeded() else {
            throw AddExpenseIntentError.locked
        }

        let container = try DataStore.makeContainer()
        let context = ModelContext(container)
        SeedData.ensureDefaults(in: context)
        SeedData.ensureLedgerDefaults(in: context)

        var lines: [SavedLine] = []
        for row in rows {
            let tx = MoneyTransaction(
                amount: row.amount,
                type: row.type,
                categoryId: row.categoryId,
                note: row.note,
                date: row.date,
                source: .voice,
                currency: row.currency,
                accountId: row.accountId
            )
            context.insert(tx)
            lines.append(SavedLine(summary: row.summary))
            if row.type == .expense {
                await AccountLimitService.evaluateAccountId(row.accountId, in: context)
            }
        }

        try context.save()
        republishWidgetSnapshot(context: context)

        let activity = NSUserActivity(activityType: "com.checkmoney.logSpokenExpense")
        activity.title = L10n.string("intent.spoken.title")
        activity.isEligibleForSearch = true
        activity.isEligibleForPrediction = true
        activity.suggestedInvocationPhrase = "Add in Check Money"
        activity.becomeCurrent()

        return lines
    }

    private static func resolve(phrase: String) async throws -> [ResolvedRow] {
        let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AddExpenseIntentError.emptyPhrase }

        let container = try DataStore.makeContainer()
        let context = ModelContext(container)
        SeedData.ensureDefaults(in: context)
        SeedData.ensureLedgerDefaults(in: context)

        let categories = (try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? []
        let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []
        let goals = (try? context.fetch(FetchDescriptor<MoneyGoal>())) ?? []
        let entryCurrency = CurrencySettings.readEntryCurrency()
        let locale = AppSettingsStore.readPreferredLanguage().locale

        let drafts = VoiceParser.parseMany(
            rawText: trimmed,
            categories: categories,
            accounts: accounts,
            goals: goals
        )
        guard !drafts.isEmpty else { throw AddExpenseIntentError.parseFailed }

        var rows: [ResolvedRow] = []
        for draft in drafts {
            // Negations must never persist. Other blocksAutosave cases (approx, transfer,
            // refund, debt, collapsed multi) still go through Siri confirm → save.
            if SharedVoiceParser.isNegationSpeech(draft.rawText) { continue }
            // Recurring speech needs the in-app confirm UI — skip quietly in background.
            if draft.frequency != nil { continue }
            // Account transfers must not persist as a Siri spend.
            if draft.isAccountTransfer { continue }
            guard let amount = draft.amount, amount > 0 else { continue }

            var categoryId = draft.categoryId
            if categoryId == nil {
                categoryId = CategoryMatcher.autoAssign(
                    text: draft.note.isEmpty ? trimmed : draft.note,
                    categories: categories,
                    preferredType: draft.type ?? .expense
                )?.id
            }
            if categoryId == nil {
                categoryId = CategoryMatcher.categories(for: draft.type ?? .expense, in: categories).first?.id
                    ?? categories.first?.id
            }
            guard let categoryId else { throw AddExpenseIntentError.noCategory }

            let currency = draft.currency ?? entryCurrency
            let accountId = draft.accountId ?? AccountCatalog.primaryId(in: accounts)
            let type = draft.type ?? .expense
            let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let rounded = (amount * 100).rounded() / 100
            let categoryName = categories.first(where: { $0.id == categoryId })?
                .displayName(locale: locale) ?? note
            let money = MoneyFormat.plainCurrency(rounded, code: currency)
            let prefix = L10n.string("intent.spoken.addedPrefix")
            rows.append(
                ResolvedRow(
                    amount: rounded,
                    type: type,
                    categoryId: categoryId,
                    categoryName: categoryName,
                    note: note.isEmpty ? nil : note,
                    currency: currency,
                    accountId: accountId,
                    date: draft.resolvedDate(),
                    summary: "\(prefix) \(categoryName) \(money)"
                )
            )
        }

        guard !rows.isEmpty else { throw AddExpenseIntentError.parseFailed }
        return rows
    }

    static func notifyAdded(summaries: [String]) async {
        guard !summaries.isEmpty else { return }
        _ = await ReminderService.requestAuthorization()
        guard await ReminderService.authorizationGranted() else { return }

        let body = summaries.joined(separator: "\n")
        let content = ReminderService.makeExpandableContent(
            title: L10n.string("intent.spoken.addedTitle"),
            fullText: body,
            kind: "siri.added"
        )
        let id = "checkmoney.siri.added.\(UUID().uuidString)"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

/// Primary Siri path: free-form “what to log” phrase → NLP → confirm → save (no UI).
///
/// App Shortcut phrases **cannot** embed a free Double/String amount. Siri matches a
/// fixed phrase with `\(.applicationName)`, then `requestValueDialog` collects
/// e.g. «7 руб продукты». Category AppEntity phrases cover «продукты» in the trigger.
struct LogSpokenExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = .init(
        "intent.spoken.title",
        defaultValue: "Log spoken expense"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "intent.spoken.description",
            defaultValue: "Parse a phrase like “coffee 5” and save it in the background."
        ))
    }

    static var isDiscoverable: Bool { true }
    static var openAppWhenRun: Bool { false }

    @Parameter(
        title: LocalizedStringResource("intent.spoken.phrase", defaultValue: "What to log"),
        requestValueDialog: IntentDialog(
            LocalizedStringResource("intent.spoken.ask", defaultValue: "What should I log?")
        )
    )
    var phrase: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$phrase)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        var spoken = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        if spoken.isEmpty {
            spoken = try await $phrase.requestValue(
                IntentDialog(
                    LocalizedStringResource("intent.spoken.ask", defaultValue: "What should I log?")
                )
            )
            spoken = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let preview = try await SpokenExpenseWriter.preview(phrase: spoken)
        let previewText = preview.map(\.summary).joined(separator: "; ")
        let confirm = String(format: L10n.string("intent.spoken.confirm"), previewText)
        // Parameter-scoped confirm keeps AppIntent.perform non-mutating (Xcode 26).
        _ = try await $phrase.requestConfirmation(
            for: spoken,
            dialog: IntentDialog(stringLiteral: confirm)
        )

        let lines = try await SpokenExpenseWriter.save(phrase: spoken)
        await SpokenExpenseWriter.notifyAdded(summaries: lines.map(\.summary))
        let dialog = lines.map(\.summary).joined(separator: "; ")
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

/// Siri path with category as AppEntity — enables phrases like
/// «Добавь расход продукты в Чек Мани» (category slotted; amount asked next).
struct AddCategorizedExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = .init(
        "intent.categoryAdd.title",
        defaultValue: "Add categorized expense"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "intent.categoryAdd.description",
            defaultValue: "Log an expense in a named category; Siri asks for the amount."
        ))
    }

    static var isDiscoverable: Bool { true }
    static var openAppWhenRun: Bool { false }

    @Parameter(
        title: LocalizedStringResource("intent.category.type", defaultValue: "Category"),
        requestValueDialog: IntentDialog(
            LocalizedStringResource("intent.category.ask", defaultValue: "Which category?")
        )
    )
    var category: ExpenseCategoryEntity

    @Parameter(
        title: LocalizedStringResource("intent.add.amountTitle", defaultValue: "Amount"),
        requestValueDialog: IntentDialog(
            LocalizedStringResource("intent.add.askAmount", defaultValue: "What amount?")
        )
    )
    var amount: Double

    @Parameter(
        title: LocalizedStringResource("intent.add.noteTitle", defaultValue: "Note"),
        default: ""
    )
    var note: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$amount) to \(\.$category)") {
            \.$note
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount > 0 else { throw AddExpenseIntentError.invalidAmount }

        let container = try DataStore.makeContainer()
        let context = ModelContext(container)
        SeedData.ensureDefaults(in: context)
        SeedData.ensureLedgerDefaults(in: context)

        let categories = (try? context.fetch(FetchDescriptor<MoneyCategory>())) ?? []
        let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []
        // Seed id / SwiftData id / localized title — ensureDefaults already ran.
        let resolvedId = categories.first(where: { $0.id == category.id })?.id
            ?? categories.first(where: { $0.effectiveSeedKey == category.id })?.id
            ?? categories.first(where: {
                TextNormalizer.normalize($0.displayName()) == TextNormalizer.normalize(category.title)
            })?.id
        guard let resolvedId else { throw AddExpenseIntentError.noCategory }

        let currency = CurrencySettings.readEntryCurrency()
        let accountId = AccountCatalog.primaryId(in: accounts)
        let rounded = (amount * 100).rounded() / 100
        let resolvedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let locale = AppSettingsStore.readPreferredLanguage().locale
        let categoryName = categories.first(where: { $0.id == resolvedId })?
            .displayName(locale: locale) ?? category.title
        let money = MoneyFormat.plainCurrency(rounded, code: currency)
        let prefix = L10n.string("intent.spoken.addedPrefix")
        let summary = "\(prefix) \(categoryName) \(money)"

        _ = try await $amount.requestConfirmation(
            for: amount,
            dialog: IntentDialog(
                stringLiteral: String(format: L10n.string("intent.spoken.confirm"), summary)
            )
        )

        guard await AppLockService.authorizeWriteIfNeeded() else {
            throw AddExpenseIntentError.locked
        }

        let tx = MoneyTransaction(
            amount: rounded,
            type: .expense,
            categoryId: resolvedId,
            note: resolvedNote.isEmpty ? nil : resolvedNote,
            date: .now,
            source: .voice,
            currency: currency,
            accountId: accountId
        )
        context.insert(tx)
        try context.save()
        await AccountLimitService.evaluateAccountId(accountId, in: context)
        republishWidgetSnapshot(context: context)

        return .result(dialog: IntentDialog(stringLiteral: summary))
    }
}

/// Free-form text from Shortcuts / Share Sheet — same background writer as Siri.
struct LogExpenseFromTextIntent: AppIntent {
    static var title: LocalizedStringResource = .init(
        "intent.logText.title",
        defaultValue: "Log from text"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "intent.logText.description",
            defaultValue: "Parse a phrase like “coffee 5” and save it in the background."
        ))
    }

    static var isDiscoverable: Bool { true }
    static var openAppWhenRun: Bool { false }

    @Parameter(
        title: LocalizedStringResource("intent.spoken.phrase", defaultValue: "Phrase"),
        requestValueDialog: IntentDialog(
            LocalizedStringResource("intent.spoken.ask", defaultValue: "What should I log?")
        )
    )
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let lines = try await SpokenExpenseWriter.save(phrase: text)
        await SpokenExpenseWriter.notifyAdded(summaries: lines.map(\.summary))
        let dialog = lines.map(\.summary).joined(separator: "; ")
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

/// Opens CheckMoney into voice / dictation mode (Action Button / Shortcuts / App Shortcuts).
///
/// Control Center and Home/Lock widget buttons use `WidgetOpenVoiceIntent` (same quick-action
/// store). Free-form mic still needs the app foreground - widgets cannot listen in-place.
struct OpenVoiceExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = .init(
        "intent.voice.title",
        defaultValue: "Record expense"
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
        Summary("Record expense")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        SharedWidgetQuickActionStore.save(.voice)
        return .result()
    }
}

/// Simplest Siri entry: no parameters at all, opens the manual “Add expense” sheet.
struct OpenAddExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = .init(
        "intent.openAdd.title",
        defaultValue: "New expense"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "intent.openAdd.description",
            defaultValue: "Open CheckMoney on the new expense form."
        ))
    }

    static var isDiscoverable: Bool { true }
    static var openAppWhenRun: Bool { true }

    static var parameterSummary: some ParameterSummary {
        Summary("Open the new expense form")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        SharedWidgetQuickActionStore.save(.text)
        return .result()
    }
}

@MainActor
private func republishWidgetSnapshot(context: ModelContext) {
    let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []
    let txs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
    WidgetSnapshotStore.publish(
        transactions: txs,
        displayCurrency: CurrencySettings.readDisplayCurrency(),
        settings: AppSettingsStore.shared,
        accounts: accounts
    )
}

/// Siri / Spotlight App Shortcuts — must compile into the **main app** target.
///
/// App Shortcut phrases may only interpolate `\(.applicationName)` or
/// AppEntity/AppEnum parameters — **not** free Double/String (`\($phrase)` / amount).
/// Spoken amount+note is collected via `requestValueDialog` after the phrase matches.
struct CheckMoneyShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .teal } // brand #539999

    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        // Up to ~10 development-language phrases; more RU/EN/BE variants live in AppShortcuts.xcstrings.
        // A phrase must not repeat across shortcuts in one locale, or Siri can't route it.
        AppShortcut(
            intent: LogSpokenExpenseIntent(),
            phrases: [
                "Add in \(.applicationName)",
                "Log an expense in \(.applicationName)",
                "Add a spend in \(.applicationName)",
                "Record a spend in \(.applicationName)",
                "Log expense in \(.applicationName)",
                "Add expense in \(.applicationName)",
                "Record expense in \(.applicationName)",
                "New spend in \(.applicationName)",
                "Save a spend in \(.applicationName)",
                "Spent in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource(
                "intent.spoken.title",
                defaultValue: "Log spoken expense",
                table: "AppShortcuts"
            ),
            systemImageName: "text.badge.plus"
        )
        AppShortcut(
            intent: AddCategorizedExpenseIntent(),
            phrases: [
                "Add \(\.$category) expense in \(.applicationName)",
                "Log \(\.$category) spend in \(.applicationName)",
                "Record \(\.$category) in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource(
                "intent.categoryAdd.title",
                defaultValue: "Add categorized expense",
                table: "AppShortcuts"
            ),
            systemImageName: "tag.fill"
        )
        AppShortcut(
            intent: OpenVoiceExpenseIntent(),
            phrases: [
                "Voice entry in \(.applicationName)",
                "Dictate expense in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource(
                "intent.voice.title",
                defaultValue: "Record expense",
                table: "AppShortcuts"
            ),
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: AddExpenseIntent(),
            phrases: [
                "Add amount expense in \(.applicationName)",
                "Enter expense amount in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource(
                "intent.add.title",
                defaultValue: "Add expense",
                table: "AppShortcuts"
            ),
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: OpenAddExpenseIntent(),
            phrases: [
                "Open new expense in \(.applicationName)",
                "New expense form in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource(
                "intent.openAdd.title",
                defaultValue: "New expense",
                table: "AppShortcuts"
            ),
            systemImageName: "square.and.pencil"
        )
    }
}

/// Settings / onboarding Siri hint. Siri matches App Shortcut phrases only in **its own**
/// language (Settings → Siri → Language), not the app UI language, and has no Belarusian.
/// Every phrase here must exist in AppShortcuts.xcstrings (scripts/siri-phrases-selftest.mjs).
enum SiriPhraseHint {
    /// Honest working triggers → then Siri asks «Что записать?» / «What should I log?»
    static let russianPhrases = [
        "Добавь в Чек Мани",
        "Запиши расход в Чек Мани",
        "Потратил в Чек Мани",
    ]
    static let englishPhrases = [
        "Add in Check Money",
        "Log an expense in Check Money",
        "Spent in Check Money",
    ]
    /// Category AppEntity path (amount asked after category match).
    static let russianCategoryPhrases = ["Добавь расход продукты в Чек Мани"]
    static let englishCategoryPhrases = ["Add Food expense in Check Money"]
    /// No-parameter entry (OpenAddExpenseIntent): opens the form, nothing to answer.
    static let russianOpenFormPhrases = ["Добавить расход в Чек Мани"]
    static let englishOpenFormPhrases = ["Open new expense in Check Money"]

    /// Device language stands in for Siri's: `INPreferences` needs the Siri entitlement,
    /// which this app doesn't have, and calling it from a view body crashed Settings.
    static var siriLanguageCode: String { Locale.preferredLanguages.first ?? "" }

    private static func isRussian(_ code: String) -> Bool {
        code.lowercased().hasPrefix("ru")
    }

    static func phrases(siriLanguageCode: String) -> [String] {
        isRussian(siriLanguageCode) ? russianPhrases : englishPhrases
    }

    static func categoryPhrases(siriLanguageCode: String) -> [String] {
        isRussian(siriLanguageCode) ? russianCategoryPhrases : englishCategoryPhrases
    }

    static func openFormPhrases(siriLanguageCode: String) -> [String] {
        isRussian(siriLanguageCode) ? russianOpenFormPhrases : englishOpenFormPhrases
    }

    static var currentPhrases: [String] {
        phrases(siriLanguageCode: siriLanguageCode)
    }

    static func openFormLine() -> String {
        let quoted = openFormPhrases(siriLanguageCode: siriLanguageCode)
            .map { String(format: L10n.string("siri.hint.quoted"), $0) }
            .joined(separator: L10n.string("siri.hint.or"))
        return String(format: L10n.string("siri.hint.openForm"), quoted)
    }

    static func categoryLine() -> String {
        let quoted = categoryPhrases(siriLanguageCode: siriLanguageCode)
            .map { String(format: L10n.string("siri.hint.quoted"), $0) }
            .joined(separator: L10n.string("siri.hint.or"))
        return String(format: L10n.string("siri.hint.category"), quoted)
    }

    static func languageLine() -> String {
        let code = siriLanguageCode
        return String(format: L10n.string("siri.check.language"), code.isEmpty ? "-" : code)
    }

    static func body() -> String {
        let quoted = currentPhrases
            .map { String(format: L10n.string("siri.hint.quoted"), $0) }
            .joined(separator: L10n.string("siri.hint.or"))
        return String(format: L10n.string("siri.hint.body"), quoted)
    }
}
