import AppIntents
import Foundation

/// Opens CheckMoney on Watch and starts voice capture.
/// Assignable to Ultra Action Button / Smart Stack / Shortcuts / complication taps.
struct WatchOpenDictateIntent: AppIntent {
    static var title: LocalizedStringResource = .init(
        "watch.intent.dictate.title",
        defaultValue: "Dictate expense"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "watch.intent.dictate.description",
            defaultValue: "Open CheckMoney on Apple Watch and start dictation."
        ))
    }

    static var openAppWhenRun: Bool { true }
    /// Discoverable so Ultra Action Button / Shortcuts can pick it.
    static var isDiscoverable: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult {
        // UserDefaults + in-process flag (WatchQuickAction) - no the Watch app store here:
        // this file also compiles into CheckMoneyWatchWidgets.
        WatchQuickAction.save(.dictate)
        NotificationCenter.default.post(name: .watchStartDictate, object: nil)
        return .result()
    }
}

extension Notification.Name {
    static let watchStartDictate = Notification.Name("CheckMoney.watchStartDictate")
}
