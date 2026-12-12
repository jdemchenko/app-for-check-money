import Foundation

/// Explicit speech-recognition language. Hard-binds `SFSpeechRecognizer` locales —
/// no hidden English fallback when the user (or Auto via app UI) chose Russian / Belarusian.
enum SpeechRecognitionLanguage: String, CaseIterable, Identifiable, Equatable {
    case automatic = "auto"
    case russian = "ru"
    case belarusian = "be"
    case english = "en"

    static let defaultsKey = "voice.speechLanguage"
    static let confirmedKey = "voice.speechLanguage.confirmed"

    var id: String { rawValue }

    /// Resolved ASR mode after applying Auto → app UI language.
    enum Resolved: Equatable {
        case russian
        case belarusian
        case english
    }

    static var current: SpeechRecognitionLanguage {
        get {
            let raw = UserDefaults.standard.string(forKey: defaultsKey) ?? automatic.rawValue
            return SpeechRecognitionLanguage(rawValue: raw) ?? .automatic
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
        }
    }

    static var hasConfirmedChoice: Bool {
        UserDefaults.standard.bool(forKey: confirmedKey)
    }

    static func select(_ value: SpeechRecognitionLanguage) {
        current = value
        UserDefaults.standard.set(true, forKey: confirmedKey)
    }

    static func clearForDataReset() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        UserDefaults.standard.removeObject(forKey: confirmedKey)
    }

    /// One-shot Home tip until the user picks a language (onboarding / settings / tip).
    static var shouldPromptOnHome: Bool {
        !hasConfirmedChoice
    }

    func resolved(appLanguageCode: String?) -> Resolved {
        switch self {
        case .russian:
            return .russian
        case .belarusian:
            return .belarusian
        case .english:
            return .english
        case .automatic:
            let code = (appLanguageCode ?? "ru").lowercased()
            let lang = String(code.prefix { $0 != "-" && $0 != "_" })
            switch lang {
            case "be":
                return .belarusian
            case "en":
                return .english
            default:
                // ru and unknown → Russian (BYN-first; never invent English for Auto+ru).
                return .russian
            }
        }
    }

    var titleKey: String {
        switch self {
        case .automatic: return "voice.speechLang.auto"
        case .russian: return "voice.speechLang.ru"
        case .belarusian: return "voice.speechLang.be"
        case .english: return "voice.speechLang.en"
        }
    }

    var subtitleKey: String {
        switch self {
        case .automatic: return "voice.speechLang.auto.hint"
        case .russian: return "voice.speechLang.ru.hint"
        case .belarusian: return "voice.speechLang.be.hint"
        case .english: return "voice.speechLang.en.hint"
        }
    }
}
