import Foundation

/// Maps system / framework errors to short human copy for UI.
/// Never surface raw `localizedDescription`, domain codes, or stack text.
enum UserFacingError {
    /// Generic save / persistence failure already localized as `store.saveFailed`.
    static var saveFailed: String { L10n.string("store.saveFailed") }

    /// Container could not open — body copy without technical detail.
    static var storeUnavailable: String { L10n.string("store.failed") }

    /// Speech / mic recognition failed mid-session.
    static var voiceRecognitionFailed: String { L10n.string("voice.recognitionFailed") }

    /// Speech session activation failed (also used by SpeechRecognizer).
    static var voiceSessionFailed: String { L10n.string("voice.sessionFailed") }

    /// FX refresh failed while cached/static rates remain.
    static var ratesRefreshFailed: String { L10n.string("settings.ratesRefreshFailed") }

    /// Prefer known friendly keys; never return empty or bare "Error".
    static func speech(_ error: Error) -> String {
        let ns = error as NSError
        let text = ns.localizedDescription.lowercased()
        if text.contains("session activation failed")
            || text.contains("activating")
            || ns.code == 560_557_684
            || ns.domain == NSOSStatusErrorDomain {
            return voiceSessionFailed
        }
        if text.contains("no speech")
            || text.contains("speech recognition")
            || ns.domain == "kAFAssistantErrorDomain" {
            return voiceRecognitionFailed
        }
        return voiceRecognitionFailed
    }
}
