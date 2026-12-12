import SwiftUI
import UniformTypeIdentifiers

/// PNG export of the quiet month-summary card for `ShareLink`.
///
/// Uses both `DataRepresentation` and `FileRepresentation` so Messages / Mail / Files
/// can all pick up a PNG. The temp file is written up front and exported with
/// `allowAccessingOriginalFile: true` - without that flag ShareLink often opens
/// empty / fails silently because the share process cannot read the temp URL.
struct MonthSummaryShareImage: Transferable {
    let image: UIImage
    let fileURL: URL
    let suggestedName: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            if let data = try? Data(contentsOf: item.fileURL), !data.isEmpty {
                return data
            }
            guard let data = item.image.pngData(), !data.isEmpty else {
                throw MonthSummaryShareError.renderFailed
            }
            return data
        }
        FileRepresentation(exportedContentType: .png) { item in
            guard FileManager.default.fileExists(atPath: item.fileURL.path) else {
                throw MonthSummaryShareError.renderFailed
            }
            return SentTransferredFile(item.fileURL, allowAccessingOriginalFile: true)
        }
    }
}

enum MonthSummaryShareError: Error {
    case renderFailed
}

@MainActor
enum MonthSummaryShare {
    /// Logical share canvas (portrait card). Retina scale applied by `ImageRenderer`.
    static let canvasSize = CGSize(width: 720, height: 960)

    /// Renders a PNG into a unique temp file. Returns `nil` if ImageRenderer fails.
    static func makeImage(
        snapshot: StatsSnapshot,
        colorScheme: ColorScheme,
        referenceDate: Date = .now
    ) -> MonthSummaryShareImage? {
        let increased = UITraitCollection.current.accessibilityContrast == .high
        // DwC is not a WritableKeyPath for ImageRenderer - pass explicitly.
        let differentiate = UIAccessibility.shouldDifferentiateWithoutColor
        let content = MonthSummaryCardView(
            snapshot: snapshot,
            referenceDate: referenceDate,
            shareLayout: true,
            colorScheme: colorScheme,
            forceIncreasedContrast: increased,
            forceDifferentiateWithoutColor: differentiate,
            animateEntrance: false,
            quietInApp: false
        )
        .environment(\.colorScheme, colorScheme)
        .environment(\.locale, L10n.uiLocale)
        // Reduce Motion is not a WritableKeyPath; shareLayout + animateEntrance: false
        // already force the static final card for ImageRenderer.
        .frame(width: canvasSize.width, height: canvasSize.height)

        let renderer = ImageRenderer(content: content)
        // Scale 2 keeps memory modest while staying sharp enough for share sheets.
        renderer.scale = 2
        renderer.isOpaque = true
        guard let image = renderer.uiImage, image.size.width > 1, image.size.height > 1 else {
            return nil
        }
        guard let data = image.pngData(), !data.isEmpty else { return nil }

        let month = referenceDate.formatted(
            .dateTime.year().month(.twoDigits).locale(Locale(identifier: "en_US_POSIX"))
        )
        let suggestedName = "CheckMoney-\(month).png"
        // Unique folder + `.png` name so ShareLink preview / Files get a real PNG URL.
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("CheckMoney-share-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        let url = folder.appendingPathComponent(suggestedName)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return nil
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }

        return MonthSummaryShareImage(
            image: image,
            fileURL: url,
            suggestedName: suggestedName
        )
    }

    /// Writes PNG bytes for selftests / diagnostics (no ShareLink).
    static func writePNGForTesting(
        snapshot: StatsSnapshot,
        colorScheme: ColorScheme = .dark,
        referenceDate: Date = .now,
        to directory: URL = FileManager.default.temporaryDirectory
    ) throws -> URL {
        guard let payload = makeImage(
            snapshot: snapshot,
            colorScheme: colorScheme,
            referenceDate: referenceDate
        ) else {
            throw MonthSummaryShareError.renderFailed
        }
        let dest = directory.appendingPathComponent(payload.suggestedName)
        if dest.path != payload.fileURL.path {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: payload.fileURL, to: dest)
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: dest.path)
        let size = attrs[.size] as? NSNumber
        guard let size, size.intValue > 64 else {
            throw MonthSummaryShareError.renderFailed
        }
        return dest
    }
}
