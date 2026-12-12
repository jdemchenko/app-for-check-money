import Foundation
import SwiftData

@Model
final class MoneyCategory {
    /// Business id (deterministic for seed categories). Not CloudKit-unique.
    var id: String = ""
    var nameRu: String = ""
    var nameEn: String = ""
    /// "expense" | "income" | "both"
    var kindRaw: String = CategoryKind.expense.rawValue
    var keywordsCSV: String = ""
    var colorHex: String = "8E8E93"
    var symbolName: String = "tag"
    var isDefault: Bool = false
    var sortOrder: Int = 0
    /// Stable seed slug (`food`, `transport`, …). Empty for user-created categories.
    /// CloudKit-safe: optional with empty default.
    var seedKey: String = ""
    /// User edited the display name of a seed category - keep stored nameRu/nameEn.
    /// CloudKit-safe: optional with false default.
    var nameCustomized: Bool = false
    /// User edited kind / keywords / color / symbol of a seed category.
    /// When true, launch refresh must not wipe those fields.
    /// CloudKit-safe: optional with false default.
    var presentationCustomized: Bool = false

    init(
        id: String = UUID().uuidString,
        nameRu: String,
        nameEn: String,
        kind: CategoryKind,
        keywords: [String],
        colorHex: String,
        symbolName: String,
        isDefault: Bool = false,
        sortOrder: Int = 0,
        seedKey: String = "",
        nameCustomized: Bool = false,
        presentationCustomized: Bool = false
    ) {
        self.id = id
        self.nameRu = nameRu
        self.nameEn = nameEn
        self.kindRaw = kind.rawValue
        self.keywordsCSV = keywords.joined(separator: ",")
        self.colorHex = colorHex
        self.symbolName = symbolName
        self.isDefault = isDefault
        self.sortOrder = sortOrder
        self.seedKey = seedKey
        self.nameCustomized = nameCustomized
        self.presentationCustomized = presentationCustomized
    }

    var kind: CategoryKind {
        get { CategoryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var keywords: [String] {
        get {
            keywordsCSV
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        set {
            keywordsCSV = newValue
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: ",")
        }
    }

    /// Display name for the current app/UI language.
    /// Seed categories without a user rename use Localizable.strings.
    func displayName(locale: Locale = .current) -> String {
        let lang = L10n.resolvedLanguageCode(fallbackLocale: locale)
        if usesLocalizedSeedName,
           let key = effectiveSeedKey {
            let l10nKey = SharedCategoryLocalization.localizationKey(seedKey: key)
            let value = L10n.string(l10nKey)
            if value != l10nKey { return value }
            if let shared = SharedCategoryLocalization.name(seedKey: key, languageCode: lang) {
                return shared
            }
        }
        switch SharedCategoryLocalization.normalizeLanguageCode(lang) {
        case "ru", "be":
            return nameRu.isEmpty ? nameEn : nameRu
        default:
            return nameEn.isEmpty ? nameRu : nameEn
        }
    }

    var effectiveSeedKey: String? {
        if !seedKey.isEmpty, SharedCategoryLocalization.isSeedKey(seedKey) {
            return seedKey
        }
        if SharedCategoryLocalization.isSeedKey(id) {
            return id
        }
        return nil
    }

    var usesLocalizedSeedName: Bool {
        guard effectiveSeedKey != nil else { return false }
        return !nameCustomized
    }
}

enum CategoryKind: String, CaseIterable, Identifiable, Codable {
    case expense
    case income
    case both

    var id: String { rawValue }

    func matches(_ type: TransactionType) -> Bool {
        switch self {
        case .both: return true
        case .expense: return type == .expense
        case .income: return type == .income
        }
    }
}

enum TransactionType: String, CaseIterable, Identifiable, Codable {
    case expense
    case income

    var id: String { rawValue }
}
