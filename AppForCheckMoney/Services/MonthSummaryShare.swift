import SwiftUI
import UniformTypeIdentifiers

/// PNG export of the quiet period-summary card.
///
/// Prefer presenting `UIImage` via `ShareSheet` / `UIActivityViewController`
/// (same path as Settings CSV). `ShareLink` + off-screen `Transferable` often
/// opens an empty sheet when `ImageRenderer` yields a blank bitmap or the temp
/// file is not yet readable by the share extension process.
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
    ///
    /// Call from a presented sheet (or after the first layout pass). Share-layout
    /// cards must avoid `GeometryReader` — ImageRenderer gives that reader a zero
    /// size and historically produced empty / broken share sheets.
    static func makeImage(
        snapshot: StatsSnapshot,
        colorScheme: ColorScheme,
        referenceDate: Date = .now,
        periodTitle: String? = nil
    ) -> MonthSummaryShareImage? {
        let increased = UITraitCollection.current.accessibilityContrast == .high
        let differentiate = UIAccessibility.shouldDifferentiateWithoutColor
        let title = periodTitle ?? Self.defaultPeriodTitle(for: snapshot.period, referenceDate: referenceDate)
        let content = MonthSummaryCardView(
            snapshot: snapshot,
            referenceDate: referenceDate,
            periodTitle: title,
            shareLayout: true,
            colorScheme: colorScheme,
            forceIncreasedContrast: increased,
            forceDifferentiateWithoutColor: differentiate,
            animateEntrance: false,
            quietInApp: false
        )
        .environment(\.colorScheme, colorScheme)
        .environment(\.locale, L10n.uiLocale)
        .environment(\.dynamicTypeSize, .large)
        .frame(width: canvasSize.width, height: canvasSize.height)

        let renderer = ImageRenderer(content: content)
        // Scale 2 keeps memory modest while staying sharp enough for share sheets.
        renderer.scale = 2
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(width: canvasSize.width, height: canvasSize.height)
        guard let image = renderer.uiImage,
              image.size.width > 1,
              image.size.height > 1,
              // Reject blank / near-empty bitmaps (common when GeometryReader had zero size).
              !isVisuallyEmpty(image)
        else {
            return nil
        }
        guard let data = image.pngData(), data.count > 64 else { return nil }

        let stamp = referenceDate.formatted(
            .dateTime.year().month(.twoDigits).day(.twoDigits).locale(Locale(identifier: "en_US_POSIX"))
        )
        let periodTag = snapshot.period.rawValue
        let suggestedName = "CheckMoney-\(periodTag)-\(stamp).png"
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

    static func defaultPeriodTitle(for period: StatsPeriod, referenceDate: Date = .now) -> String {
        switch period {
        case .week:
            return L10n.string("stats.weekSummary")
        case .month:
            return referenceDate.formatted(.dateTime.month(.wide).year().locale(L10n.uiLocale))
        case .all:
            return L10n.string("stats.allSummary")
        }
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

    /// Cheap blank-frame guard: all-white / all-black / near-zero variance PNGs.
    private static func isVisuallyEmpty(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return true }
        let w = min(cg.width, 32)
        let h = min(cg.height, 32)
        guard w > 0, h > 0 else { return true }
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &data,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return true }
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minV = 255
        var maxV = 0
        var i = 0
        while i < data.count {
            let v = Int(data[i])
            minV = min(minV, v)
            maxV = max(maxV, v)
            i += 4
        }
        return (maxV - minV) < 8
    }
}
