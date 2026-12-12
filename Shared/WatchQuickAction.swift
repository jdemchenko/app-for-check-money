import Foundation

/// One-shot launch hint from Watch complications / Action Button → Watch dictate screen.
/// Lives in the Watch app container (`UserDefaults.standard`); AppIntent with
/// `openAppWhenRun` runs inside the app, so no App Groups are required.
enum WatchQuickAction: String {
    case dictate

    private static let defaultsKey = "watch.quickAction.pending"

    static func save(_ action: WatchQuickAction) {
        UserDefaults.standard.set(action.rawValue, forKey: defaultsKey)
    }

    /// Peek without clearing (Root can switch to Dictate before Dictate consumes).
    static func peek() -> WatchQuickAction? {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
              let action = WatchQuickAction(rawValue: raw)
        else { return nil }
        return action
    }

    /// Returns and clears the pending action (if any).
    static func consume() -> WatchQuickAction? {
        guard let action = peek() else { return nil }
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        return action
    }
}
