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
        WatchQuickAction.save(.dictate)
        // Flag survives cold start until Dictate / Root consume it (NotificationCenter
        // alone can fire before SwiftUI subscribers exist).
        WatchStore.shared.pendingDictateLaunch = true
        NotificationCenter.default.post(name: .watchStartDictate, object: nil)
        return .result()
    }
}

extension Notification.Name {
    static let watchStartDictate = Notification.Name("CheckMoney.watchStartDictate")
}
