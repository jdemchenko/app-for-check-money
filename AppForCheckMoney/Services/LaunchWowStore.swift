import Foundation
import Combine
import SwiftUI

/// First-install mic+cards splash (+ one light return pulse in that same process).
/// Persisted via UserDefaults — reinstall clears the flag. Later launches skip straight to Home
/// with no overlay and no artificial delay. Never blocks Face ID or onboarding.
@MainActor
final class LaunchWowStore: ObservableObject {
    static let shared = LaunchWowStore()

    private static let playedKey = "launch.wow.played"
    /// Hard ceiling so a cancelled/torn-down overlay can never leave a black cold phase forever.
    private static let coldWatchdogNanoseconds: UInt64 = 12_000_000_000

    enum Phase: Equatable {
        case idle
        case cold
        case returning
    }

    @Published private(set) var phase: Phase = .idle
    /// Home listens — one-shot balance reveal / mic pulse after first-install wow.
    @Published private(set) var homePulseToken: Int = 0

    private var coldPlayedThisProcess = false
    private var returnPlayedThisProcess = false
    private var sawBackgroundThisProcess = false
    private var pendingAfterUnlock: Phase?
    /// Snapshot at process start: true only until the install has already seen the splash.
    private let entranceAllowedThisProcess: Bool
    private var coldWatchdogTask: Task<Void, Never>?
    private var coldGeneration: UInt64 = 0

    private init() {
        entranceAllowedThisProcess = !UserDefaults.standard.bool(forKey: Self.playedKey)
    }

    private func markPlayed() {
        UserDefaults.standard.set(true, forKey: Self.playedKey)
    }

    /// Call when the UI is free to show wow (unlocked, or lock disabled).
    func considerColdLaunch(reduceMotion: Bool) {
        guard !coldPlayedThisProcess else { return }
        coldPlayedThisProcess = true
        guard entranceAllowedThisProcess else {
            phase = .idle
            return
        }
        if reduceMotion {
            markPlayed()
            phase = .idle
            return
        }
        enterCold()
    }

    /// Face ID still up — remember cold so we play after unlock (first install only).
    func deferColdUntilUnlock() {
        guard !coldPlayedThisProcess else { return }
        guard entranceAllowedThisProcess else {
            coldPlayedThisProcess = true
            return
        }
        pendingAfterUnlock = .cold
    }

    func onUnlocked(reduceMotion: Bool) {
        if let pending = pendingAfterUnlock {
            pendingAfterUnlock = nil
            if pending == .cold {
                considerColdLaunch(reduceMotion: reduceMotion)
                if reduceMotion {
                    notifyHomeReadyIfNeeded()
                }
            } else if pending == .returning {
                playReturn(reduceMotion: reduceMotion)
            }
        }
    }

    func onBackground() {
        sawBackgroundThisProcess = true
    }

    /// One light return pulse only during the first-install process (never on later launches).
    func onBecameActive(unlocked: Bool, reduceMotion: Bool) {
        guard entranceAllowedThisProcess else { return }
        guard sawBackgroundThisProcess else { return }
        guard !returnPlayedThisProcess else { return }
        guard coldPlayedThisProcess else { return }
        guard phase == .idle else { return }
        if !unlocked {
            pendingAfterUnlock = .returning
            return
        }
        playReturn(reduceMotion: reduceMotion)
    }

    func finishOverlay() {
        // Cold + return both hand off to Home hero (count-up / mic pulse).
        let handoff = phase == .cold || phase == .returning
        cancelColdWatchdog()
        phase = .idle
        if handoff {
            markPlayed()
            homePulseToken &+= 1
        }
    }

    /// Overlay appeared — arm a watchdog so UIKit/SwiftUI teardown cannot pin a black canvas.
    func armColdWatchdog() {
        guard phase == .cold else { return }
        let generation = coldGeneration
        coldWatchdogTask?.cancel()
        coldWatchdogTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.coldWatchdogNanoseconds)
            guard !Task.isCancelled else { return }
            guard phase == .cold, coldGeneration == generation else { return }
            finishOverlay()
        }
    }

    private func enterCold() {
        coldGeneration &+= 1
        phase = .cold
        armColdWatchdog()
    }

    private func cancelColdWatchdog() {
        coldWatchdogTask?.cancel()
        coldWatchdogTask = nil
    }

    private func playReturn(reduceMotion: Bool) {
        guard entranceAllowedThisProcess else { return }
        returnPlayedThisProcess = true
        phase = .idle
        // No second brand splash — Home does a ~0.6s balance reveal + mic pulse.
        homePulseToken &+= 1
        _ = reduceMotion
    }

    /// When Reduce Motion skips the first-install overlay, still nudge Home once.
    func notifyHomeReadyIfNeeded() {
        guard entranceAllowedThisProcess else { return }
        guard coldPlayedThisProcess, homePulseToken == 0 else { return }
        markPlayed()
        homePulseToken &+= 1
    }
}
