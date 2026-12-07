import AppIntents
import Foundation

/// Opens CheckMoney on Home and starts voice capture.
///
/// Honest limit: Home Screen widgets cannot access the microphone and cannot
/// show `requestValue` / Siri Ask dialogs from `Button(intent:)`. Free-form
/// voice entry therefore requires bringing the app forward (`openAppWhenRun`).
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
