import Foundation
import LocalAuthentication

enum AppLockService {
    /// Mirrored from `AppRootHost` — true when the UI lock is off or the user has unlocked.
    @MainActor
    static var isSessionUnlocked: Bool = true

    /// URL / CSV / Siri writes must not land while Face ID cover is up.
    @MainActor
    static var allowsDataWrites: Bool {
        let lockOn = AppSettingsStore.shared.lockEnabled
        return !lockOn || isSessionUnlocked
    }

    static var biometryLabel: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return L10n.string("lock.faceID")
        case .touchID: return L10n.string("lock.touchID")
        case .opticID: return L10n.string("lock.opticID")
        default: return L10n.string("lock.passcode")
        }
    }

    static var biometrySymbol: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default: return "lock.fill"
        }
    }

    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = L10n.string("common.cancel")
        var error: NSError?
        // Prefer biometrics+passcode fallback.
        let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
            ? .deviceOwnerAuthentication
            : .deviceOwnerAuthenticationWithBiometrics
        guard context.canEvaluatePolicy(policy, error: &error) else {
            return false
        }
        return await withCheckedContinuation { cont in
            context.evaluatePolicy(policy, localizedReason: reason) { ok, _ in
                cont.resume(returning: ok)
            }
        }
    }

    /// For App Intents / background writers when the UI session may be locked.
    @MainActor
    static func authorizeWriteIfNeeded() async -> Bool {
        guard AppSettingsStore.shared.lockEnabled else { return true }
        if isSessionUnlocked { return true }
        return await authenticate(reason: L10n.string("lock.unlockToSave"))
    }
}

extension Notification.Name {
    /// Posted after Face ID / passcode unlock so Home can consume deferred widget quick-actions.
    static let checkMoneyDidUnlock = Notification.Name("checkMoneyDidUnlock")
}
