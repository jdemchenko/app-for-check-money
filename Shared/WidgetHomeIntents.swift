import AppIntents
import Foundation

/// Opens CheckMoney on Home and starts voice capture.
///
/// Honest limits:
/// - Home Screen / Lock Screen / Control widgets cannot listen to the mic in-place.
/// - On the Lock Screen, the system unlocks first (Face ID / passcode), then the app opens.
/// - Free-form voice therefore uses `openAppWhenRun = true` and a one-shot Home quick action.
///
/// Not discoverable in Shortcuts/Siri: the main-app `OpenVoiceExpenseIntent` owns Action Button /
/// Shortcuts / App Shortcuts. This intent stays for Control Center + widget buttons only.
struct WidgetOpenVoiceIntent: AppIntent {
    static var title: LocalizedStringResource = .init(
        "intent.voice.title",
        defaultValue: "Record expense"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "intent.voice.description",
            defaultValue: "Open CheckMoney and start voice expense entry."
        ))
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
    static var title: LocalizedStringResource = .init(
        "intent.openAdd.title",
        defaultValue: "New expense"
    )
    static var description: IntentDescription {
        IntentDescription(.init(
            "intent.openAdd.description",
            defaultValue: "Open CheckMoney and add an expense with the keyboard."
        ))
    }

    static var openAppWhenRun: Bool { true }
    static var isDiscoverable: Bool { false }

    @MainActor
    func perform() async throws -> some IntentResult {
        SharedWidgetQuickActionStore.save(.text)
        return .result()
    }
}
