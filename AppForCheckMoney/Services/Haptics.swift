import CoreHaptics
import UIKit

/// The app's tactile language. Every call is silent when the in-app switch is off,
/// and UIKit generators stay silent when System Haptics is off in iOS Settings.
@MainActor
enum Haptics {
    nonisolated static let enabledKey = "settings.haptics.enabled"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// Glass buttons and primary actions.
    static func tap() {
        guard isEnabled else { return }
        lightGenerator.impactOccurred(intensity: 0.55)
    }

    /// Choosing a chip or a segment.
    static func selection() {
        guard isEnabled else { return }
        selectionGenerator.selectionChanged()
    }

    /// Finger lands on the mic: a firm press into glass.
    static func micDown() {
        guard isEnabled else { return }
        if !play(.micDown) { mediumGenerator.impactOccurred(intensity: 0.8) }
    }

    /// Finger lifts off the mic.
    static func micUp() {
        guard isEnabled else { return }
        if !play(.micUp) { softGenerator.impactOccurred(intensity: 0.5) }
    }

    /// Hold-to-talk crossed the lock threshold (Telegram-style pin).
    static func micLock() {
        guard isEnabled else { return }
        if !play(.micLock) { mediumGenerator.impactOccurred(intensity: 0.95) }
    }

    /// A record is saved: a soft tick, then a fuller coin-like beat.
    static func saved() {
        guard isEnabled else { return }
        if !play(.saved) { notificationGenerator.notificationOccurred(.success) }
    }

    /// Quiet positive cue (under budget).
    static func soft() {
        guard isEnabled else { return }
        softGenerator.impactOccurred(intensity: 0.7)
    }

    /// Nothing was saved: no amount heard, empty clipboard, missing category.
    static func warning() {
        guard isEnabled else { return }
        notificationGenerator.notificationOccurred(.warning)
    }

    /// Store write failed.
    static func error() {
        guard isEnabled else { return }
        notificationGenerator.notificationOccurred(.error)
    }

    /// Wakes the Taptic Engine ahead of an expected beat (mic hold, confirm sheet).
    static func prepare() {
        guard isEnabled else { return }
        notificationGenerator.prepare()
        mediumGenerator.prepare()
    }

    // MARK: - Core Haptics

    private enum Pattern {
        case micDown
        case micUp
        case micLock
        case saved
    }

    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    private static var engine: CHHapticEngine?
    private static var engineUnavailable = false

    /// Returns false when Core Haptics cannot play, so callers fall back to UIKit generators.
    private static func play(_ pattern: Pattern) -> Bool {
        guard let engine = readyEngine() else { return false }
        do {
            try engine.start()
            let player = try engine.makePlayer(with: try makePattern(pattern))
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            return false
        }
    }

    private static func readyEngine() -> CHHapticEngine? {
        if let engine { return engine }
        guard !engineUnavailable,
              CHHapticEngine.capabilitiesForHardware().supportsHaptics
        else {
            engineUnavailable = true
            return nil
        }
        do {
            let made = try CHHapticEngine()
            made.playsHapticsOnly = true
            made.isAutoShutdownEnabled = true
            made.resetHandler = { [weak made] in
                try? made?.start()
            }
            engine = made
            return made
        } catch {
            engineUnavailable = true
            return nil
        }
    }

    private static func makePattern(_ pattern: Pattern) throws -> CHHapticPattern {
        let events: [CHHapticEvent]
        switch pattern {
        case .micDown:
            events = [
                transient(at: 0, intensity: 0.75, sharpness: 0.5),
                continuous(at: 0.01, duration: 0.09, intensity: 0.3, sharpness: 0.1),
            ]
        case .micUp:
            events = [transient(at: 0, intensity: 0.45, sharpness: 0.2)]
        case .micLock:
            events = [
                transient(at: 0, intensity: 0.7, sharpness: 0.45),
                transient(at: 0.05, intensity: 1.0, sharpness: 0.55),
            ]
        case .saved:
            events = [
                transient(at: 0, intensity: 0.5, sharpness: 0.3),
                transient(at: 0.085, intensity: 1.0, sharpness: 0.6),
            ]
        }
        return try CHHapticPattern(events: events, parameters: [])
    }

    private static func transient(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: time
        )
    }

    private static func continuous(
        at time: TimeInterval,
        duration: TimeInterval,
        intensity: Float,
        sharpness: Float
    ) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: time,
            duration: duration
        )
    }
}
