import SwiftUI
import UniformTypeIdentifiers

/// PNG export of the quiet month-summary card for `ShareLink`.
struct MonthSummaryShareImage: Transferable {
    let image: UIImage
    let suggestedName: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { item in
            guard let data = item.image.pngData() else {
                throw MonthSummaryShareError.renderFailed
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(item.suggestedName)
            try data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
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

    static func makeImage(
        snapshot: StatsSnapshot,
        colorScheme: ColorScheme,
        referenceDate: Date = .now
    ) -> MonthSummaryShareImage? {
        let increased = UITraitCollection.current.accessibilityContrast == .high
        let content = MonthSummaryCardView(
            snapshot: snapshot,
            referenceDate: referenceDate,
            shareLayout: true,
            colorScheme: colorScheme,
            forceIncreasedContrast: increased,
            animateEntrance: false
        )
        .environment(\.colorScheme, colorScheme)
        .environment(\.locale, L10n.uiLocale)
        // Reduce Motion is not a WritableKeyPath; shareLayout + animateEntrance: false
        // already force the static final card for ImageRenderer.
        .frame(width: canvasSize.width, height: canvasSize.height)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage else { return nil }

        let month = referenceDate.formatted(
            .dateTime.year().month(.twoDigits).locale(Locale(identifier: "en_US_POSIX"))
        )
        return MonthSummaryShareImage(
            image: image,
            suggestedName: "CheckMoney-\(month).png"
        )
    }
}
