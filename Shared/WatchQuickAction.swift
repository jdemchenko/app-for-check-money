import Foundation

/// One-shot launch hint from Watch complications / Action Button → Watch dictate screen.
/// Lives in the Watch app container (`UserDefaults.standard`); AppIntent with
/// `openAppWhenRun` runs inside the app, so no App Groups are required.
///
/// Also keeps an in-process flag so cold-start SwiftUI can react before
/// `UserDefaults` round-trips (and without referencing `the Watch app store`, which is
/// not linked into the Watch widgets target that also compiles the intent).
enum WatchQuickAction: String {
    case dictate

    private static let defaultsKey = "watch.quickAction.pending"
    /// Process-local mirror set by the intent; cleared by Dictate / Root consumers.
    private static var pendingInProcess: WatchQuickAction?

    static func save(_ action: WatchQuickAction) {
        UserDefaults.standard.set(action.rawValue, forKey: defaultsKey)
        pendingInProcess = action
    }

    /// Peek without clearing (Root can switch to Dictate before Dictate consumes).
    static func peek() -> WatchQuickAction? {
        if let pendingInProcess { return pendingInProcess }
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
              let action = WatchQuickAction(rawValue: raw)
        else { return nil }
        return action
    }

    /// Returns and clears the pending action (if any).
    static func consume() -> WatchQuickAction? {
        let action = peek()
        pendingInProcess = nil
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        return action
    }
}
