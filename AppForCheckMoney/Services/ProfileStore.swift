import Foundation
import Combine

/// Legacy cleanup only. Display name comes from Sign in with Apple (`AccountStore`).
/// Kept so the Xcode project file list stays unchanged (no pbxproj churn).
@MainActor
final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()

    private enum LegacyKey {
        static let displayName = "profile.displayName"
    }

    private static let avatarFileName = "profile-avatar.jpg"

    private init(defaults: UserDefaults = .standard, fileManager: FileManager = .default) {
        // Drop old local name / avatar so Settings never shows «Гость» or a photo again.
        defaults.removeObject(forKey: LegacyKey.displayName)

        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let dir = base.appendingPathComponent("Profile", isDirectory: true)
        let avatarURL = dir.appendingPathComponent(Self.avatarFileName, isDirectory: false)
        try? fileManager.removeItem(at: avatarURL)
        try? fileManager.removeItem(at: dir)
    }
}
