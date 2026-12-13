import CoreText
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Official Belarusian ruble graphic sign (Б + crossbar). Unicode has no code point yet,
/// so iPhone UI amounts use U+E000 from the bundled `CheckMoneyBYN.ttf`.
///
/// Format amounts via `CurrencyAmountFormat` / `MoneyFormat` / `SharedMoneyFormat` so BYN
/// never regresses to a raw PUA on CSV / notifications / Siri / Lock Screen accessories /
/// **watchOS**. Those surfaces use plain `"Br"` — never emit the PUA there.
///
/// **Rendering (iPhone):** do not rely on `UIFontDescriptor.cascadeList` through SwiftUI
/// `Font(uiFont)` — on device (esp. with `.monospacedDigit()` / rounded / semibold) the
/// cascade is dropped and U+E000 becomes `.notdef` tofu. Always draw amounts via `BynText` /
/// `attributed(_:…)` which applies `Font.custom(CheckMoneyBYN)` to every U+E000 run explicitly.
///
/// **watchOS:** `CurrencyAmountFormat` emits `"Br"`; `attributed` / `BynText` also plainify
/// any leftover PUA so Watch never depends on the custom face (bundled for parity only).
enum BynCurrencySymbol {
    /// Private Use Area glyph provided by CheckMoneyBYN.ttf.
    static let character = "\u{E000}"
    /// Plain-text / export / notification / accessibility fallback.
    static let plainText = "Br"
    /// PostScript name (nameID 6) + family (nameID 1) in CheckMoneyBYN.ttf.
    static let fontName = "CheckMoneyBYN"
    static let fontResource = "CheckMoneyBYN.ttf"

    private static var didRegisterFont = false

    /// Belt-and-suspenders with UIAppFonts — safe to call from app / widget / watch entry.
    /// Skips `CTFontManagerRegisterFontsForURL` when the face is already loaded via
    /// Info.plist `UIAppFonts` (avoids `GSFont … already registered` console noise).
    @discardableResult
    static func registerFontIfNeeded() -> Bool {
        if didRegisterFont {
            #if canImport(UIKit)
            return UIFont(name: fontName, size: 12) != nil
            #else
            return true
            #endif
        }
        didRegisterFont = true

        #if canImport(UIKit)
        // Main app target lists CheckMoneyBYN.ttf in UIAppFonts — already registered.
        if UIFont(name: fontName, size: 12) != nil {
            return true
        }
        #endif

        var registered = false
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "CheckMoneyBYN", withExtension: "ttf"),
            Bundle.main.url(forResource: "CheckMoneyBYN", withExtension: "ttf", subdirectory: "Fonts"),
            Bundle.main.url(forResource: fontResource, withExtension: nil),
            Bundle.main.url(forResource: fontResource, withExtension: nil, subdirectory: "Fonts"),
        ]
        for case let url? in candidates {
            var error: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                registered = true
                break
            }
        }
        if !registered, let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) {
            for url in urls where url.lastPathComponent == fontResource {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                registered = true
                break
            }
        }
        #if canImport(UIKit)
        return UIFont(name: fontName, size: 12) != nil || registered
        #else
        return registered
        #endif
    }

    // MARK: - Attributed rendering (device-safe)

    /// Builds an `AttributedString` with system (or fixed) typography on the whole string and
    /// `Font.custom(CheckMoneyBYN)` on every U+E000 run so the glyph cannot fall to `.notdef`.
    /// On watchOS, any U+E000 is replaced with `"Br"` first (system font only).
    static func attributed(
        _ string: String,
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        monospacedDigit: Bool = false
    ) -> AttributedString {
        #if os(watchOS)
        let resolved = CurrencyAmountFormat.plainifying(string)
        #else
        let resolved = string
        registerFontIfNeeded()
        #endif
        var result = AttributedString(resolved)
        guard !resolved.isEmpty else { return result }

        var base = Font.system(size: size, weight: weight, design: design)
        if monospacedDigit {
            base = base.monospacedDigit()
        }
        result.font = base

        #if !os(watchOS)
        applyGlyphFont(to: &result, size: size)
        #endif
        return result
    }

    /// Dynamic Type variant — resolves point size from the matching text style.
    static func attributed(
        _ string: String,
        style: Font.TextStyle,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        monospacedDigit: Bool = false
    ) -> AttributedString {
        let size = pointSize(for: style)
        return attributed(
            string,
            size: size,
            weight: weight,
            design: design,
            monospacedDigit: monospacedDigit
        )
    }

    private static func applyGlyphFont(to attributed: inout AttributedString, size: CGFloat) {
        guard attributed.characters.contains(where: { String($0) == character }) else { return }
        let glyphFont = Font.custom(fontName, size: size)
        var search = attributed.startIndex
        while search < attributed.endIndex,
              let range = attributed[search...].range(of: character)
        {
            attributed[range].font = glyphFont
            search = range.upperBound
        }
    }

    private static func pointSize(for style: Font.TextStyle) -> CGFloat {
        #if canImport(UIKit)
        return UIFont.preferredFont(forTextStyle: uiTextStyle(style)).pointSize
        #else
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline: return 17
        case .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 17
        }
        #endif
    }

    // MARK: - Legacy cascade fonts (non-amount chrome only)

    #if canImport(UIKit)
    /// System font with CheckMoneyBYN in the cascade. Prefer `BynText` for any string that may
    /// contain U+E000 — cascade through SwiftUI is unreliable on device.
    static func embedding(_ base: UIFont) -> UIFont {
        registerFontIfNeeded()
        let size = base.pointSize > 0 ? base.pointSize : UIFont.preferredFont(forTextStyle: .body).pointSize
        let bynDesc = UIFontDescriptor(fontAttributes: [
            .name: fontName,
            .size: size,
        ])
        let cascaded = base.fontDescriptor.addingAttributes([
            .cascadeList: [bynDesc],
        ])
        return UIFont(descriptor: cascaded, size: size)
    }

    static func uiFont(
        forTextStyle style: UIFont.TextStyle,
        weight: UIFont.Weight? = nil,
        design: UIFontDescriptor.SystemDesign = .default
    ) -> UIFont {
        registerFontIfNeeded()
        let preferred = UIFont.preferredFont(forTextStyle: style)
        let size = preferred.pointSize
        var descriptor = preferred.fontDescriptor
        if design != .default, let designed = descriptor.withDesign(design) {
            descriptor = designed
        }
        if let weight {
            var traits = (descriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]) ?? [:]
            traits[.weight] = weight
            descriptor = descriptor.addingAttributes([.traits: traits])
        }
        let base = UIFont(descriptor: descriptor, size: size)
        return embedding(base)
    }

    static func font(
        _ style: Font.TextStyle,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> Font {
        Font(uiFont(
            forTextStyle: uiTextStyle(style),
            weight: uiWeight(weight),
            design: uiDesign(design)
        ))
    }

    static func system(
        size: CGFloat,
        weight: UIFont.Weight = .regular,
        design: UIFontDescriptor.SystemDesign = .default
    ) -> Font {
        registerFontIfNeeded()
        var descriptor = UIFont.systemFont(ofSize: size, weight: weight).fontDescriptor
        if design != .default, let designed = descriptor.withDesign(design) {
            descriptor = designed
        }
        let base = UIFont(descriptor: descriptor, size: size)
        return Font(embedding(base))
    }

    private static func uiTextStyle(_ style: Font.TextStyle) -> UIFont.TextStyle {
        switch style {
        case .largeTitle: return .largeTitle
        case .title: return .title1
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .body: return .body
        case .callout: return .callout
        case .subheadline: return .subheadline
        case .footnote: return .footnote
        case .caption: return .caption1
        case .caption2: return .caption2
        @unknown default: return .body
        }
    }

    private static func uiWeight(_ weight: Font.Weight) -> UIFont.Weight {
        if weight == .ultraLight { return .ultraLight }
        if weight == .thin { return .thin }
        if weight == .light { return .light }
        if weight == .medium { return .medium }
        if weight == .semibold { return .semibold }
        if weight == .bold { return .bold }
        if weight == .heavy { return .heavy }
        if weight == .black { return .black }
        return .regular
    }

    private static func uiDesign(_ design: Font.Design) -> UIFontDescriptor.SystemDesign {
        if design == .serif { return .serif }
        if design == .rounded { return .rounded }
        if design == .monospaced { return .monospaced }
        return .default
    }
    #else
    static func font(
        _ style: Font.TextStyle,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> Font {
        .system(style, design: design).weight(weight)
    }

    static func system(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> Font {
        .system(size: size, weight: weight, design: design)
    }
    #endif
}

/// Central UI helper for any string that may contain the BYN PUA glyph.
/// Applies CheckMoneyBYN as an explicit attributed font run on U+E000.
struct BynText: View {
    private let attributed: AttributedString

    init(
        _ content: String,
        style: Font.TextStyle = .body,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        monospacedDigit: Bool = false
    ) {
        attributed = BynCurrencySymbol.attributed(
            content,
            style: style,
            weight: weight,
            design: design,
            monospacedDigit: monospacedDigit
        )
    }

    init(
        _ content: String,
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        monospacedDigit: Bool = false
    ) {
        attributed = BynCurrencySymbol.attributed(
            content,
            size: size,
            weight: weight,
            design: design,
            monospacedDigit: monospacedDigit
        )
    }

    var body: some View {
        Text(attributed)
    }
}
