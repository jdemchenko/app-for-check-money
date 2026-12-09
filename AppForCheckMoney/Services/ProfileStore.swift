import Foundation
import Combine

/// Legacy cleanup only (old local display name / avatar). No Apple account profile.
/// Kept so the Xcode project file list stays unchanged (no pbxproj churn).
@MainActor
final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()

    private enum LegacyKey {
        static let displayName = "profile.displayName"
        // Dead auth prefs - safe to drop; ledger data is untouched.
        static let accountState = "account.state"
        static let appleFullName = "account.apple.fullName"
        static let appleEmail = "account.apple.email"
        static let iCloudSyncEnabled = "account.sync.icloud.enabled"
        static let syncFrequency = "account.sync.frequency"
        static let firstAccountGateDone = "account.gate.done"
    }

    private static let avatarFileName = "profile-avatar.jpg"

    private init(defaults: UserDefaults = .standard, fileManager: FileManager = .default) {
        // Drop old local name / avatar so Settings never shows «Гость» or a photo again.
        defaults.removeObject(forKey: LegacyKey.displayName)
        for key in [
            LegacyKey.accountState,
            LegacyKey.appleFullName,
            LegacyKey.appleEmail,
            LegacyKey.iCloudSyncEnabled,
            LegacyKey.syncFrequency,
            LegacyKey.firstAccountGateDone,
        ] {
            defaults.removeObject(forKey: key)
        }

        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let dir = base.appendingPathComponent("Profile", isDirectory: true)
        let avatarURL = dir.appendingPathComponent(Self.avatarFileName, isDirectory: false)
        try? fileManager.removeItem(at: avatarURL)
        try? fileManager.removeItem(at: dir)
    }
}
