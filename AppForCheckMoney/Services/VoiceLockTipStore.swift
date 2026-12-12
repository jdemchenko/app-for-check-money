import Foundation

/// One-shot discoverability tip for swipe-up lock (Telegram-style).
enum VoiceLockTipStore {
    static let defaultsKey = "voice.lockTip.shown"

    static var hasBeenShown: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }

    static var shouldShow: Bool { !hasBeenShown }

    static func markShown() {
        UserDefaults.standard.set(true, forKey: defaultsKey)
    }

    /// Settings «Delete all data» — show the tip again for a fresh install feel.
    static func clearForDataReset() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }
}
