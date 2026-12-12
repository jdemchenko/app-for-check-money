import Foundation

/// Watch UI language follows the phone in-app language synced via `WatchSnapshot.languageCode`.
/// Falls back to the watch/system locale only when no snapshot language is available yet.
enum WatchL10n {
    enum Lang { case ru, be, en }

    /// UserDefaults mirror written whenever a snapshot arrives (survives process relaunch).
    static let syncedLanguageDefaultsKey = "watch.ui.languageCode"

    static var lang: Lang {
        if let synced = UserDefaults.standard.string(forKey: syncedLanguageDefaultsKey), !synced.isEmpty {
            return lang(from: synced)
        }
        if let snap = LocalSyncStore.readSnapshot()?.languageCode, !snap.isEmpty {
            return lang(from: snap)
        }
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

    static func applySyncedLanguageCode(_ raw: String?) {
        guard let raw, !raw.isEmpty else { return }
        let normalized = SharedCategoryLocalization.normalizeLanguageCode(raw)
        UserDefaults.standard.set(normalized, forKey: syncedLanguageDefaultsKey)
    }

    private static func lang(from raw: String) -> Lang {
        let code = raw.lowercased()
        if code.hasPrefix("be") { return .be }
        if code.hasPrefix("ru") { return .ru }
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
