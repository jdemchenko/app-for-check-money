import Foundation
import UIKit
import Combine

/// Local display profile (name + cropped avatar). Extensible for a future signed-in account.
@MainActor
final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()

    enum Key {
        static let displayName = "profile.displayName"
    }

    private static let avatarFileName = "profile-avatar.jpg"
    private let defaults: UserDefaults
    private let fileManager: FileManager

    @Published var displayName: String {
        didSet {
            let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != displayName {
                displayName = trimmed
                return
            }
            defaults.set(trimmed, forKey: Key.displayName)
        }
    }

    @Published private(set) var avatarImage: UIImage?

    /// Placeholder when no custom name is set.
    var resolvedDisplayName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L10n.string("profile.namePlaceholder") : trimmed
    }

    var hasCustomName: Bool {
        !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private init(
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default
    ) {
        self.defaults = defaults
        self.fileManager = fileManager
        displayName = defaults.string(forKey: Key.displayName) ?? ""
        avatarImage = Self.loadAvatar(fileManager: fileManager)
    }

    func setAvatar(_ image: UIImage?) {
        guard let image else {
            removeAvatarFile()
            avatarImage = nil
            return
        }
        guard let data = image.jpegData(compressionQuality: 0.88) else { return }
        do {
            try data.write(to: Self.avatarURL(fileManager: fileManager), options: .atomic)
            avatarImage = image
        } catch {
            // Keep previous avatar if write fails.
        }
    }

    func clearAvatar() {
        setAvatar(nil)
    }

    private func removeAvatarFile() {
        let url = Self.avatarURL(fileManager: fileManager)
        try? fileManager.removeItem(at: url)
    }

    private static func avatarURL(fileManager: FileManager) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let dir = base.appendingPathComponent("Profile", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent(avatarFileName, isDirectory: false)
    }

    private static func loadAvatar(fileManager: FileManager) -> UIImage? {
        let url = avatarURL(fileManager: fileManager)
        guard fileManager.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else {
            return nil
        }
        return image
    }
}
