import Foundation
import UIKit
import Combine
import ImageIO

/// Local display profile (name + cropped avatar). Extensible for a future signed-in account.
@MainActor
final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()

    enum Key {
        static let displayName = "profile.displayName"
    }

    /// On-disk / in-memory avatar edge (points @1x). Keeps Settings paint cheap.
    static let avatarPixelSize: CGFloat = 512
    /// Row/thumbnail decode size (points @3x ≈ 384px).
    static let thumbnailPixelSize: CGFloat = 128 * 3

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

    /// Small bitmap for Settings / edit row (never a multi‑megapixel camera image).
    @Published private(set) var avatarThumbnail: UIImage?
    @Published private(set) var isSavingAvatar = false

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
        avatarThumbnail = nil
        // Avoid main-thread JPEG decode during first Settings paint.
        Task { await reloadAvatarFromDisk() }
    }

    func setAvatar(_ image: UIImage?) {
        guard let image else {
            removeAvatarFile()
            avatarThumbnail = nil
            return
        }
        isSavingAvatar = true
        let target = Self.avatarPixelSize
        let thumbTarget = Self.thumbnailPixelSize
        let url = Self.avatarURL(fileManager: fileManager)
        Task.detached(priority: .userInitiated) {
            let normalized = ProfileImageProcessing.normalizedOrientation(image)
            let square = ProfileImageProcessing.scaleToFillSquare(normalized, edge: target)
                ?? normalized
            let data = square.jpegData(compressionQuality: 0.86)
            let thumb = ProfileImageProcessing.downsample(
                image: square,
                maxPixelSize: thumbTarget
            ) ?? square
            if let data {
                try? data.write(to: url, options: .atomic)
            }
            await MainActor.run {
                self.avatarThumbnail = thumb
                self.isSavingAvatar = false
            }
        }
    }

    func clearAvatar() {
        setAvatar(nil)
    }

    private func reloadAvatarFromDisk() async {
        let url = Self.avatarURL(fileManager: fileManager)
        let thumbTarget = Self.thumbnailPixelSize
        let thumb: UIImage? = await Task.detached(priority: .utility) {
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            if let data = try? Data(contentsOf: url),
               let down = ProfileImageProcessing.downsample(data: data, maxPixelSize: thumbTarget) {
                return down
            }
            return nil
        }.value
        avatarThumbnail = thumb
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
}

// MARK: - Image helpers (downsample / orientation)

enum ProfileImageProcessing {
    /// Max long-edge for the cropper working bitmap (fast gestures, enough detail).
    static let cropWorkingMaxPixel: CGFloat = 1600

    static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
            return UIImage(data: data).map { normalizedOrientation($0) }
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return UIImage(data: data).map { normalizedOrientation($0) }
        }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    static func downsample(image: UIImage, maxPixelSize: CGFloat) -> UIImage? {
        let normalized = normalizedOrientation(image)
        let longest = max(normalized.size.width * normalized.scale, normalized.size.height * normalized.scale)
        guard longest > maxPixelSize else { return normalized }
        guard let data = normalized.jpegData(compressionQuality: 0.95) else { return normalized }
        return downsample(data: data, maxPixelSize: maxPixelSize) ?? normalized
    }

    /// Bake EXIF orientation into `.up` pixels so crop math matches on-screen drawing.
    static func normalizedOrientation(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    static func scaleToFillSquare(_ image: UIImage, edge: CGFloat) -> UIImage? {
        let normalized = normalizedOrientation(image)
        let size = normalized.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = max(edge / size.width, edge / size.height)
        let scaled = CGSize(width: size.width * scale, height: size.height * scale)
        let origin = CGPoint(
            x: (edge - scaled.width) / 2,
            y: (edge - scaled.height) / 2
        )
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: edge, height: edge), format: format)
        return renderer.image { _ in
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: edge, height: edge)).addClip()
            normalized.draw(in: CGRect(origin: origin, size: scaled))
        }
    }

    /// Size that aspect-fills `crop` at userScale == 1.
    static func coverSize(imageSize: CGSize, crop: CGFloat) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGSize(width: crop, height: crop)
        }
        let s = max(crop / imageSize.width, crop / imageSize.height)
        return CGSize(width: imageSize.width * s, height: imageSize.height * s)
    }

    static func clampOffset(
        _ offset: CGSize,
        userScale: CGFloat,
        coverSize: CGSize,
        crop: CGFloat
    ) -> CGSize {
        let w = coverSize.width * userScale
        let h = coverSize.height * userScale
        let maxX = max(0, (w - crop) / 2)
        let maxY = max(0, (h - crop) / 2)
        return CGSize(
            width: min(maxX, max(-maxX, offset.width)),
            height: min(maxY, max(-maxY, offset.height))
        )
    }
}
