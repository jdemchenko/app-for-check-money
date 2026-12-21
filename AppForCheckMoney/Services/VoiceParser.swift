import Foundation

struct VoiceDraft: Equatable {
    var amount: Double?
    var type: TransactionType?
    var categoryId: String?
    var note: String
    var rawText: String
    /// True when a category keyword actually matched (not a blind fallback).
    var categoryMatchedByKeyword: Bool
    /// Explicit currency from speech (USD/EUR/RUB/BYN/…).
    /// `nil` for bare amounts without a unit — use Settings **entry** currency.
    /// Bare «руб»/«р» follow `CurrencySettings.bareRubleCurrency`.
    var currency: AppCurrency?
    /// Recurring cadence from speech (`weekly` / `monthly`).
    var frequency: RecurringFrequency?
    /// Calendar day offset vs today: `0` today, `-1` yesterday.
    var dayOffset: Int?
    /// `morning` / `evening` from speech (optional).
    var dayPart: String?
    /// Subscription brand id for confirm logos (`apple_music`, `spotify`, …).
    var subscriptionBrand: String?
    /// Named account from speech; `nil` → book onto primary at save.
    var accountId: String?
    /// Goal top-up from speech; when set, save as linked piggy transfer.
    var goalId: String?
    /// Negation / refund / collapsed-multi — never autosave.
    var blocksAutosave: Bool
    /// Account↔account move from speech. Confirm as a transfer, never as a spend.
    var isAccountTransfer: Bool
    /// Destination wallet for a spoken transfer.
    var transferToAccountId: String?

    /// Happy-path autosave: amount + keyword category, not a recurring rule.
    /// Shared-budget destination always confirms (H6/V6) — never silent autosave into CKShare.
    var isAutosaveReady: Bool {
        guard !blocksAutosave else { return false }
        guard !isAccountTransfer else { return false }
        guard frequency == nil else { return false }
        guard let amount, amount > 0, amount.isFinite else { return false }
        if let accountId, accountId.contains("__cm_shared__") { return false }
        return categoryMatchedByKeyword && categoryId != nil
    }

    var isRecurring: Bool { frequency != nil }

    init(
        amount: Double?,
        type: TransactionType?,
        categoryId: String?,
        note: String,
        rawText: String,
        categoryMatchedByKeyword: Bool,
        currency: AppCurrency?,
        frequency: RecurringFrequency? = nil,
        dayOffset: Int? = nil,
        dayPart: String? = nil,
        subscriptionBrand: String? = nil,
        accountId: String? = nil,
        goalId: String? = nil,
        blocksAutosave: Bool = false,
        isAccountTransfer: Bool = false,
        transferToAccountId: String? = nil
    ) {
        self.amount = amount
        self.type = type
        self.categoryId = categoryId
        self.note = note
        self.rawText = rawText
        self.categoryMatchedByKeyword = categoryMatchedByKeyword
        self.currency = currency
        self.frequency = frequency
        self.dayOffset = dayOffset
        self.dayPart = dayPart
        self.subscriptionBrand = subscriptionBrand
        self.accountId = accountId
        self.goalId = goalId
        self.blocksAutosave = blocksAutosave
        self.isAccountTransfer = isAccountTransfer
        self.transferToAccountId = transferToAccountId
    }

    init(from shared: SharedVoiceDraft) {
        amount = shared.amount
        type = shared.typeRaw.flatMap { TransactionType(rawValue: $0) }
        categoryId = shared.categoryId
        note = shared.note
        rawText = shared.rawText
        categoryMatchedByKeyword = shared.categoryMatchedByKeyword
        currency = shared.currencyRaw.flatMap { AppCurrency(rawValue: $0) }
        frequency = shared.frequencyRaw.flatMap { RecurringFrequency(rawValue: $0) }
        dayOffset = shared.dayOffset
        dayPart = shared.dayPart
        subscriptionBrand = shared.subscriptionBrandRaw
        accountId = shared.accountId
        goalId = shared.goalId
        blocksAutosave = shared.blocksAutosave
        isAccountTransfer = shared.isAccountTransfer
        transferToAccountId = shared.transferToAccountId
    }

    var subscriptionBrandTitle: String? {
        guard let subscriptionBrand else { return nil }
        return SharedVoiceParser.SubscriptionBrand.displayName(for: subscriptionBrand)
    }

    var subscriptionBrandSymbol: String? {
        guard let subscriptionBrand else { return nil }
        return SharedVoiceParser.SubscriptionBrand.symbolName(for: subscriptionBrand)
    }

    /// Resolve speech-relative date to a concrete `Date` for save.
    /// Keep in sync with SharedVoiceDraft.resolvedTransactionDate (V4: dayOffset without dayPart keeps clock).
    func resolvedDate(now: Date = .now, calendar: Calendar = .current) -> Date {
        var date = now
        if let dayOffset {
            let base = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: now))
                ?? now
            // Without a day-part, keep "now" clock on that day (not 00:00).
            let comps = calendar.dateComponents([.hour, .minute, .second], from: now)
            date = calendar.date(
                bySettingHour: comps.hour ?? 12,
                minute: comps.minute ?? 0,
                second: comps.second ?? 0,
                of: base
            ) ?? base
        }
        switch dayPart {
        case "morning":
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date
        case "afternoon":
            return calendar.date(bySettingHour: 14, minute: 0, second: 0, of: date) ?? date
        case "evening":
            return calendar.date(bySettingHour: 20, minute: 0, second: 0, of: date) ?? date
        case "night":
            return calendar.date(bySettingHour: 23, minute: 0, second: 0, of: date) ?? date
        default:
            return date
        }
    }

    /// Short confirm-panel label: «вчера», «сегодня утром», …
    func dateLabel() -> String? {
        guard dayOffset != nil || dayPart != nil else { return nil }
        let day: String
        switch dayOffset {
        case -2: day = L10n.string("date.dayBeforeYesterday")
        case -1: day = L10n.string("date.yesterday")
        case 0: day = L10n.string("date.today")
        case .some(let n) where n < 0:
            day = L10n.string("date.yesterday")
        default:
            day = L10n.string("date.today")
        }
        switch dayPart {
        case "morning":
            return day + " " + L10n.string("date.morning")
        case "afternoon":
            return day + " " + L10n.string("date.afternoon")
        case "evening":
            return day + " " + L10n.string("date.evening")
        case "night":
            return day + " " + L10n.string("date.night")
        default:
            return day
        }
    }
}

/// Phone façade over shared NLP (`SharedVoiceParser` + `AmountWords`).
enum VoiceParser {
    static func parseAmount(from text: String) -> Double? {
        SharedVoiceParser.parseAmount(from: text)
    }

    static func inferType(from text: String) -> TransactionType? {
        SharedVoiceParser.inferType(from: text).flatMap { TransactionType(rawValue: $0) }
    }

    static func inferCurrency(from text: String) -> AppCurrency? {
        SharedVoiceParser.inferCurrency(from: text).flatMap { AppCurrency(rawValue: $0) }
    }

    static func parse(
        rawText: String,
        categories: [MoneyCategory],
        accounts: [MoneyAccount] = [],
        goals: [MoneyGoal] = []
    ) -> VoiceDraft {
        let sharedCats = categories.map { $0.asSharedDTO }
        var draft = SharedVoiceParser.parse(rawText: rawText, categories: sharedCats)
        SharedVoiceParser.applySharedBudgetMention(&draft)
        SharedVoiceParser.applyAccountMention(&draft, accounts: accounts.map(\.asSharedDTO))
        SharedVoiceParser.applyTransferMention(&draft, accounts: accounts.map(\.asSharedDTO))
        SharedVoiceParser.applyGoalTopUpMention(&draft, goals: goals.map(\.asSharedDTO))
        return VoiceDraft(from: draft)
    }

    /// One utterance → one or more drafts (multi-expense / recurring).
    static func parseMany(
        rawText: String,
        categories: [MoneyCategory],
        accounts: [MoneyAccount] = [],
        goals: [MoneyGoal] = []
    ) -> [VoiceDraft] {
        let sharedCats = categories.map { $0.asSharedDTO }
        var drafts = SharedVoiceParser.parseMany(rawText: rawText, categories: sharedCats)
        SharedVoiceParser.applySharedBudgetMention(to: &drafts)
        SharedVoiceParser.applyAccountMention(to: &drafts, accounts: accounts.map(\.asSharedDTO))
        SharedVoiceParser.applyTransferMention(to: &drafts, accounts: accounts.map(\.asSharedDTO))
        SharedVoiceParser.applyGoalTopUpMention(to: &drafts, goals: goals.map(\.asSharedDTO))
        return drafts.map(VoiceDraft.init(from:))
    }
}

extension MoneyCategory {
    var asSharedDTO: SharedCategoryDTO {
        SharedCategoryDTO(
            id: id,
            nameRu: nameRu,
            nameEn: nameEn,
            kindRaw: kindRaw,
            symbolName: symbolName,
            colorHex: colorHex,
            sortOrder: sortOrder,
            keywords: keywords
        )
    }
}

extension MoneyAccount {
    var asSharedDTO: SharedAccountDTO {
        SharedAccountDTO(id: id, name: name)
    }
}

extension MoneyGoal {
    var asSharedDTO: SharedGoalDTO {
        SharedGoalDTO(id: id, name: name, accountId: accountId)
    }
}

#if DEBUG
extension VoiceParser {
    static func debugSelfCheck(categories: [MoneyCategory]) -> [String] {
        SharedVoiceParser.debugSelfCheck(categories: categories.map(\.asSharedDTO))
    }
}
#endif
