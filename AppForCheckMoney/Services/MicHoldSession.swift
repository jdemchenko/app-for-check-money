import CoreGraphics
import Foundation

/// Pure hold-to-talk state machine (Telegram-style lock / cancel).
/// UI and `SpeechRecognizer` stay outside so Linux selftests can cover thresholds.
/// Lock is a trailing (right in LTR) slide toward the lock target; cancel is leading.
struct MicHoldSession: Equatable {
    enum Phase: Equatable {
        case idle
        case holding
        case locked
    }

    enum Event: Equatable {
        case began
        case locked
        case finished
        case cancelled
    }

    /// Finger travel (pt) toward trailing edge that commits lock mid-drag.
    static let lockThreshold: CGFloat = 72
    /// Finger travel (pt) toward leading edge that cancels on release while holding.
    static let cancelThreshold: CGFloat = 72
    /// On finger-up, lock if travel reached this fraction of `lockThreshold` (release on the lock target).
    static let lockReleaseFactor: CGFloat = 0.85
    /// Chevron / pull animation ramps after this fraction (lock chrome itself shows immediately).
    static let lockHintStart: CGFloat = 0.22

    /// Max silence before auto-finish once locked (no settings UI).
    static let lockedSilenceNanoseconds: UInt64 = 60_000_000_000
    /// Default VoiceOver / widget silence finish (unchanged from SpeechRecognizer).
    static let defaultSilenceNanoseconds: UInt64 = 1_600_000_000

    private(set) var phase: Phase = .idle
    private(set) var translation: CGSize = .zero

    var isIdle: Bool { phase == .idle }
    var isHolding: Bool { phase == .holding }
    var isLocked: Bool { phase == .locked }
    var isActive: Bool { phase != .idle }

    var lockProgress: CGFloat {
        guard phase == .holding else { return phase == .locked ? 1 : 0 }
        return min(1, max(0, translation.width / Self.lockThreshold))
    }

    var cancelProgress: CGFloat {
        guard phase == .holding else { return 0 }
        return min(1, max(0, -translation.width / Self.cancelThreshold))
    }

    /// Lock affordance is visible for the whole hold — discoverability before the threshold.
    var showLockHint: Bool {
        phase == .holding || phase == .locked
    }

    var willCancelOnRelease: Bool {
        phase == .holding && cancelProgress >= 1
    }

    var willLockOnRelease: Bool {
        phase == .holding && translation.width >= Self.lockThreshold * Self.lockReleaseFactor
    }

    mutating func reset() {
        phase = .idle
        translation = .zero
    }

    /// Finger down on the mic.
    mutating func touchBegan() -> Event? {
        guard phase == .idle else { return nil }
        phase = .holding
        translation = .zero
        return .began
    }

    /// Drag while holding. Returns `.locked` once the trailing threshold is crossed
    /// (finger reaches the lock target).
    mutating func touchMoved(translation: CGSize) -> Event? {
        guard phase == .holding else { return nil }
        self.translation = translation
        if translation.width >= Self.lockThreshold {
            phase = .locked
            self.translation = .zero
            return .locked
        }
        return nil
    }

    /// Finger up. Locked sessions ignore lift (primary stop / trash handle that).
    /// Releasing on the lock target also commits lock if the mid-drag threshold was not hit.
    mutating func touchEnded() -> Event? {
        switch phase {
        case .idle:
            return nil
        case .holding:
            if translation.width >= Self.lockThreshold * Self.lockReleaseFactor {
                phase = .locked
                translation = .zero
                return .locked
            }
            let cancel = -translation.width >= Self.cancelThreshold
            phase = .idle
            translation = .zero
            return cancel ? .cancelled : .finished
        case .locked:
            return nil
        }
    }

    /// Explicit stop while locked (or VoiceOver finish).
    mutating func requestStop() -> Event? {
        guard phase == .locked || phase == .holding else { return nil }
        phase = .idle
        translation = .zero
        return .finished
    }

    /// Trash / swipe cancel / VoiceOver cancel.
    mutating func requestCancel() -> Event? {
        guard phase != .idle else { return nil }
        phase = .idle
        translation = .zero
        return .cancelled
    }

    /// VoiceOver / widget path: jump straight into free dictation.
    mutating func beginLocked() -> Event? {
        guard phase == .idle else { return nil }
        phase = .locked
        translation = .zero
        return .began
    }

    /// Scene background / audio interruption: clear UI phase without inventing a new event type.
    /// Returns `.finished` when a session was active so callers can stop the engine / keep a draft.
    mutating func abandonForBackground() -> Event? {
        guard phase != .idle else { return nil }
        phase = .idle
        translation = .zero
        return .finished
    }
}
