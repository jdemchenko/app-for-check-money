import AppIntents
import Foundation

/// Opens CheckMoney on Home and starts voice capture.
///
/// Honest limits:
/// - Home Screen / Lock Screen / Control widgets cannot listen to the mic in-place.
/// - On the Lock Screen, the system unlocks first (Face ID / passcode), then the app opens.
/// - Free-form voice therefore uses `openAppWhenRun = true` and a one-shot Home quick action.
struct WidgetOpenVoiceIntent: AppIntent {
    static var title: LocalizedStringResource = "Voice expense from widget"
    static var description: IntentDescription {
        IntentDescription("Open CheckMoney and start voice expense entry.")
    }

    static var openAppWhenRun: Bool { true }
    static var isDiscoverable: Bool { false }

    @MainActor
    func perform() async throws -> some IntentResult {
        SharedWidgetQuickActionStore.save(.voice)
        return .result()
    }
}

/// Opens CheckMoney on Home and presents the manual / text add sheet.
///
/// Honest limit: widgets have no text fields; parameter prompts from widget
/// buttons are not presented by iOS. Text entry opens the app.
struct WidgetOpenTextIntent: AppIntent {
    static var title: LocalizedStringResource = "Text expense from widget"
    static var description: IntentDescription {
        IntentDescription("Open CheckMoney and add an expense with the keyboard.")
    }

    static var openAppWhenRun: Bool { true }
    static var isDiscoverable: Bool { false }

    @MainActor
    func perform() async throws -> some IntentResult {
        SharedWidgetQuickActionStore.save(.text)
        return .result()
    }
}
