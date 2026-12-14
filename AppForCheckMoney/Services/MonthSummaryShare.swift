import SwiftUI
import UniformTypeIdentifiers
import OSLog
import UIKit

/// PNG export of the quiet period-summary card.
///
/// Share only a **ready file URL** via `ShareSheet` / `UIActivityViewController`.
/// Passing `UIImage` + URL produces two Telegram previews and a blank sheet while
/// the system lazily re-encodes a multi‑MB PNG. `ShareLink` + off-screen
/// `Transferable` has the same empty-sheet failure mode.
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

/// Why `makeImage` returned nil — logged for Stats export diagnostics.
enum MonthSummaryShareRenderFailure: String, Sendable {
    case rendererReturnedNil
    case imageTooSmall
    case visuallyEmpty
    case pngEncodeFailed
    case tempDirFailed
    case writeFailed
    case fileMissing
    case noWindowScene
    case hostingSnapshotFailed
}

@MainActor
enum MonthSummaryShare {
    /// Logical width of the share card (matches on-screen export preview density).
    static let shareCanvasWidth: CGFloat = 390
    /// @3x for crisp Telegram / Photos previews.
    static let shareScale: CGFloat = 3

    /// Legacy alias — width only; height is measured from content.
    static var canvasSize: CGSize { CGSize(width: shareCanvasWidth, height: 0) }

    private static let log = Logger(subsystem: "com.jdemchenko.CheckMoney", category: "MonthSummaryShare")

    /// Last failure from `makeImage` (nil after success). Useful for sheet UI / tests.
    private(set) static var lastRenderFailure: MonthSummaryShareRenderFailure?

    /// Renders a content-height PNG into a unique temp file. Returns `nil` if rendering fails.
    ///
    /// Call after a live window scene exists (export sheet on-screen). Share cards must
    /// avoid `GeometryReader` and `BrandMark.drawingGroup` in the bitmap path.
    static func makeImage(
        snapshot: StatsSnapshot,
        colorScheme: ColorScheme,
        referenceDate: Date = .now,
        periodTitle: String? = nil
    ) -> MonthSummaryShareImage? {
        lastRenderFailure = nil
        let content = shareRootView(
            snapshot: snapshot,
            colorScheme: colorScheme,
            referenceDate: referenceDate,
            periodTitle: periodTitle
        )
        let fitted = fittedShareSize(for: content)

        if let image = renderWithImageRenderer(content, size: fitted) {
            return package(image: image, snapshot: snapshot, referenceDate: referenceDate)
        }

        let primary = lastRenderFailure
        log.error("ImageRenderer path failed (\(primary?.rawValue ?? "unknown")); trying window snapshot")

        if let image = renderWithHostingWindow(content, size: fitted) {
            log.info("Share PNG recovered via UIWindow hosting snapshot")
            return package(image: image, snapshot: snapshot, referenceDate: referenceDate)
        }

        if lastRenderFailure == nil {
            lastRenderFailure = primary ?? .hostingSnapshotFailed
        }
        log.error("MonthSummaryShare.makeImage failed: \(lastRenderFailure?.rawValue ?? "unknown", privacy: .public)")
        return nil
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
        let dest = directory.appendingPathComponent(payload.suggestedName, isDirectory: false)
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

    // MARK: - Render paths

    private static func shareRootView(
        snapshot: StatsSnapshot,
        colorScheme: ColorScheme,
        referenceDate: Date,
        periodTitle: String?
    ) -> some View {
        let increased = UITraitCollection.current.accessibilityContrast == .high
        let differentiate = UIAccessibility.shouldDifferentiateWithoutColor
        let title = periodTitle ?? Self.defaultPeriodTitle(for: snapshot.period, referenceDate: referenceDate)
        return MonthSummaryCardView(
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
        .frame(width: shareCanvasWidth, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private static func fittedShareSize<V: View>(for content: V) -> CGSize {
        let host = UIHostingController(rootView: content)
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        let fitting = host.sizeThatFits(
            in: CGSize(width: shareCanvasWidth, height: UIView.layoutFittingExpandedSize.height)
        )
        let height = max(ceil(fitting.height), 1)
        return CGSize(width: shareCanvasWidth, height: height)
    }

    private static func renderWithImageRenderer<V: View>(_ content: V, size: CGSize) -> UIImage? {
        let renderer = ImageRenderer(
            content: content.frame(width: size.width, height: size.height, alignment: .topLeading)
        )
        renderer.scale = shareScale
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
        guard let image = renderer.uiImage else {
            lastRenderFailure = .rendererReturnedNil
            log.error("ImageRenderer.uiImage is nil")
            return nil
        }
        return acceptRenderedImage(image, source: "ImageRenderer")
    }

    /// Off-screen window attached to the active scene — recovers when ImageRenderer
    /// returns nil / blank (Metal flatten / missing scene quirks).
    private static func renderWithHostingWindow<V: View>(_ content: V, size: CGSize) -> UIImage? {
        guard let scene = activeWindowScene() else {
            lastRenderFailure = .noWindowScene
            log.error("No UIWindowScene for hosting snapshot")
            return nil
        }

        let host = UIHostingController(
            rootView: content.frame(width: size.width, height: size.height, alignment: .topLeading)
        )
        host.view.bounds = CGRect(origin: .zero, size: size)
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []

        let window = UIWindow(windowScene: scene)
        // Park off-screen so the sheet does not flash a second card.
        window.frame = CGRect(x: -size.width * 2, y: 0, width: size.width, height: size.height)
        window.isHidden = false
        window.isUserInteractionEnabled = false
        window.rootViewController = host
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = shareScale
        format.opaque = true
        let uiRenderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = uiRenderer.image { _ in
            host.view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
        }
        guard image.size.width > 1, image.size.height > 1 else {
            lastRenderFailure = .hostingSnapshotFailed
            log.error("Hosting snapshot produced empty UIImage")
            return nil
        }
        return acceptRenderedImage(image, source: "UIWindowHosting")
    }

    private static func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
            ?? scenes.first
    }

    private static func acceptRenderedImage(_ image: UIImage, source: String) -> UIImage? {
        guard image.size.width > 1, image.size.height > 1 else {
            lastRenderFailure = .imageTooSmall
            log.error("\(source, privacy: .public) image too small: \(image.size.width, format: .fixed(precision: 1))x\(image.size.height, format: .fixed(precision: 1))")
            return nil
        }
        // Reject blank / near-empty bitmaps (common when GeometryReader / drawingGroup failed).
        if isVisuallyEmpty(image) {
            lastRenderFailure = .visuallyEmpty
            log.error("\(source, privacy: .public) bitmap looks empty (near-zero luminance variance)")
            return nil
        }
        lastRenderFailure = nil
        return image
    }

    private static func package(
        image: UIImage,
        snapshot: StatsSnapshot,
        referenceDate: Date
    ) -> MonthSummaryShareImage? {
        guard let data = image.pngData(), data.count > 64 else {
            lastRenderFailure = .pngEncodeFailed
            log.error("pngData missing or too small")
            return nil
        }

        // File names must stay a single path component. `.dateTime` + en_US_POSIX still
        // emits `MM/dd/yyyy`; `appendingPathComponent` treats `/` as directories → writeFailed
        // (ru locale: "Папка «….png» не существует").
        let suggestedName = ExportFileNames.suggestedName(
            periodRaw: snapshot.period.rawValue,
            date: referenceDate,
            ext: "png"
        )
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("CheckMoney-share-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            lastRenderFailure = .tempDirFailed
            log.error("temp dir create failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        let url = folder.appendingPathComponent(suggestedName, isDirectory: false)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            lastRenderFailure = .writeFailed
            log.error("PNG write failed: \(error.localizedDescription, privacy: .public) name=\(suggestedName, privacy: .public)")
            return nil
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            lastRenderFailure = .fileMissing
            log.error("PNG missing after write at \(url.path, privacy: .public)")
            return nil
        }

        lastRenderFailure = nil
        return MonthSummaryShareImage(
            image: image,
            fileURL: url,
            suggestedName: suggestedName
        )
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
