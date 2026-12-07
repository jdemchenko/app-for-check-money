import Foundation

/// How bare spoken «руб» / «р» / «рублей» map when no BYN/RUB qualifier is present.
enum SharedBareRubleCurrency: String, CaseIterable, Codable {
    case byn
    case rub

    /// Shared UserDefaults key read by `SharedVoiceParser` (phone + Watch after sync).
    static let defaultsKey = "app.currency.bareRuble"

    /// One-shot quiet prompt completion (phone Settings / onboarding).
    static let promptDoneKey = "app.currency.bareRuble.promptDone"

    static var current: SharedBareRubleCurrency {
        let raw = UserDefaults.standard.string(forKey: defaultsKey) ?? SharedBareRubleCurrency.byn.rawValue
        return SharedBareRubleCurrency(rawValue: raw) ?? .byn
    }

    static func set(_ value: SharedBareRubleCurrency) {
        UserDefaults.standard.set(value.rawValue, forKey: defaultsKey)
    }

    static var promptDone: Bool {
        get { UserDefaults.standard.bool(forKey: promptDoneKey) }
        set { UserDefaults.standard.set(newValue, forKey: promptDoneKey) }
    }

    /// Apply a value pushed from phone → Watch snapshot.
    static func applySynced(_ raw: String?) {
        guard let raw, let value = SharedBareRubleCurrency(rawValue: raw) else { return }
        set(value)
    }
}
