import Foundation

/// Watch has no in-app language switch — follow the watch/system locale (ru / be / en).
enum WatchL10n {
    enum Lang { case ru, be, en }

    static var lang: Lang {
        let codes = Locale.preferredLanguages + [
            Locale.current.language.languageCode?.identifier ?? ""
        ]
        for raw in codes {
            let code = raw.lowercased()
            if code.hasPrefix("be") { return .be }
            if code.hasPrefix("ru") { return .ru }
            if code.hasPrefix("en") { return .en }
        }
        return .en
    }

    /// Slavic UI copy (ru/be). Seed category titles use SharedCategoryLocalization by languageCode.
    static var usesSlavicCategoryNames: Bool {
        switch lang {
        case .ru, .be: return true
        case .en: return false
        }
    }

    static func tr(ru: String, be: String, en: String) -> String {
        switch lang {
        case .ru: return ru
        case .be: return be
        case .en: return en
        }
    }
}
