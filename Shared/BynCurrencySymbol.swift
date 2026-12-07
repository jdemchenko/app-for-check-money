import CoreText
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Official Belarusian ruble graphic sign (Б + crossbar). Unicode has no code point yet,
/// so UI amounts use U+E000 from the bundled `CheckMoneyBYN.ttf`.
///
/// CSV / notifications / Siri / voice stay on plain `"Br"` — never emit the PUA there.
enum BynCurrencySymbol {
    /// Private Use Area glyph provided by CheckMoneyBYN.ttf.
    static let character = "\u{E000}"
    /// Plain-text / export / notification / accessibility fallback.
    static let plainText = "Br"
    /// PostScript / family name registered via UIAppFonts.
    static let fontName = "CheckMoneyBYN"
    static let fontResource = "CheckMoneyBYN.ttf"

    private static var didRegisterFont = false

    /// Belt-and-suspenders with UIAppFonts — safe to call from app / widget / watch entry.
    static func registerFontIfNeeded() {
        guard !didRegisterFont else { return }
        didRegisterFont = true
        let names = [fontResource, (fontResource as NSString).deletingPathExtension]
        for name in names {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf")
                ?? Bundle.main.url(forResource: name, withExtension: nil)
            {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                return
            }
        }
        // Also search nested Fonts/ copies.
        if let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") {
            for url in urls where url.lastPathComponent == fontResource {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                return
            }
        }
    }

    #if canImport(UIKit)
    /// System (or any) font with CheckMoneyBYN in the cascade so U+E000 draws; digits stay SF.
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
        // Prefer `preferred.pointSize` — modified descriptors often report 0.
        let base = UIFont(descriptor: descriptor, size: size)
        return embedding(base)
    }

    /// Dynamic Type–aware SwiftUI font that can render the BYN PUA glyph.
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

    /// Fixed-size system font (hero amounts) with BYN cascade.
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
        // Font.Weight is a struct (not an enum) — compare explicitly.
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
