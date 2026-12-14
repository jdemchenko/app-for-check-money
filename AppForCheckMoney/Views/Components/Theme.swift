import SwiftUI
import UIKit

// MARK: - Design tokens (HIG / quiet Liquid Glass)
// Durable spec: docs/hig-redesign.md (Clarity · Depth · Fluidity)

enum AppTheme {
    // MARK: Radii — continuous, aligned with system grouped sections (see docs/hig-redesign.md)

    /// Controls, chips, text fields, large CTA clip.
    static let radiusControl: CGFloat = 12
    /// Grouped rows / list-like surfaces (system insetGrouped feel).
    static let radiusGroup: CGFloat = 16
    /// Standalone panels when List/Form is not used — match section cards (16…20).
    static let radiusPanel: CGFloat = 20
    /// Shared height for sheet segmented controls and Expense/Income chips.
    static let sheetControlHeight: CGFloat = 36

    static let cornerSmall: CGFloat = radiusControl
    static let cornerMedium: CGFloat = radiusGroup
    static let cornerLarge: CGFloat = radiusPanel

    // MARK: Spacing — 8pt grid, HIG page margins 16…20

    /// Vertical rhythm between major sections.
    static let spaceSection: CGFloat = 28
    /// Related blocks inside a section.
    static let spaceGroup: CGFloat = 16
    static let spaceItem: CGFloat = 12
    static let spaceTight: CGFloat = 8
    static let touchMin: CGFloat = 44
    /// Compact primary CTA height (HIG min 44, not a full-bleed slab).
    static let buttonHeightPrimary: CGFloat = 44
    /// Horizontal page inset (system content margins).
    static let pageInset: CGFloat = 16
    /// Extra scroll clearance above the floating Liquid Glass tab bar / sheet home
    /// indicator (beyond the system bottom safe area). Without this, last Form/List
    /// section cards clip and soft bottom scroll edges ghost against glass.
    static let tabBarContentClearance: CGFloat = 72

    // MARK: Color — system labels + one brand accent + semantic money

    /// Single brand teal — mic teal `#5DA7A7` darkened ~9% in HSL (same hue/sat). No other green.
    static let brandHex = "539999"
    /// Light-theme ink for teal text/icons: `#539999` on white is ~3.3:1, `#2F6B6B` is ~6:1 (WCAG AA).
    static let brandInkLightHex = "2F6B6B"
    static let accent = dynamic(dark: brandHex, light: brandInkLightHex)
    /// Soft fill for primary CTAs (~0.20 opacity of brand teal).
    static let accentSoftFill = accent.opacity(0.20)
    static let accentSoftFillPressed = accent.opacity(0.28)
    /// Semantic money — emerald income / crimson expense, separate from brand teal.
    /// Quiet Liquid Glass: richer than the old teal/coral wash, not neon.
    /// WCAG AA on glass cards (`#1C2228` / white): income ≥6.5:1 light / ≥7.9:1 dark;
    /// expense ≥6.5:1 light / ≥4.7:1 dark. Increase Contrast deepens / lifts further.
    /// Sign (+/−) stays the non-color cue; hues stay deuteranopia-apart (green vs red).
    static let income = dynamic(
        dark: "3ECF7A",
        light: "1A6B3C",
        darkIncreased: "5AE08A",
        lightIncreased: "145A32"
    )
    static let expense = dynamic(
        dark: "EC5C5C",
        light: "B42318",
        darkIncreased: "FF6E6E",
        lightIncreased: "9B1C14"
    )
    static let positive = income
    static let negative = expense

    /// Crisp 1px border language.
    static let borderWidth: CGFloat = 1.0

    // MARK: Type — SF hierarchy Large Title → Caption

    enum TypeScale {
        // Cascade includes CheckMoneyBYN so BYN U+E000 amounts render; other glyphs stay SF.
        static let largeTitle = BynCurrencySymbol.font(.largeTitle, weight: .bold)
        static let title = BynCurrencySymbol.font(.title, weight: .bold)
        static let title2 = BynCurrencySymbol.font(.title2, weight: .semibold)
        static let title3 = BynCurrencySymbol.font(.title3, weight: .semibold)
        static let headline = BynCurrencySymbol.font(.headline, weight: .semibold)
        static let body = BynCurrencySymbol.font(.body)
        static let callout = BynCurrencySymbol.font(.callout)
        static let subheadline = BynCurrencySymbol.font(.subheadline)
        static let footnote = BynCurrencySymbol.font(.footnote)
        static let caption = BynCurrencySymbol.font(.caption)
        static let caption2 = BynCurrencySymbol.font(.caption2)
        /// Prefer `BynText(..., size: 48, design: .rounded)` for money — cascade fonts drop U+E000 on device.
        static let moneyHero = BynCurrencySymbol.system(size: 48, weight: .semibold, design: .rounded)
        static let moneyTitle = BynCurrencySymbol.font(.title, weight: .semibold, design: .rounded)
    }

    // MARK: Motion — critically damped springs + press

    /// Content settle / sheet / reveal — critically damped (no bounce).
    static var springFluid: Animation {
        .spring(response: 0.48, dampingFraction: 1.0)
    }
    /// Quiet press / mic / chip feedback.
    static var springPress: Animation {
        .spring(response: 0.28, dampingFraction: 0.92)
    }
    /// Listen / toggle — slight energy, still near-critical.
    static var springSnappy: Animation {
        .spring(response: 0.34, dampingFraction: 0.88)
    }
    /// Soft panel / feedback fade.
    static var springSoft: Animation {
        .spring(response: 0.42, dampingFraction: 0.92)
    }

    // MARK: Scheme-aware surfaces («19 fixed»: metal header + glass cards)

    /// Resolves per trait collection, so it follows both the system theme and the in-app override.
    /// Optional Increase Contrast pairs keep semantic money readable when the system asks for more contrast.
    static func dynamic(
        dark: String,
        light: String,
        darkIncreased: String? = nil,
        lightIncreased: String? = nil
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let increased = traits.accessibilityContrast == .high
            let hex: String
            if traits.userInterfaceStyle == .dark {
                hex = increased ? (darkIncreased ?? dark) : dark
            } else {
                hex = increased ? (lightIncreased ?? light) : light
            }
            return UIColor(hexString: hex)
        })
    }

    static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "0C0E10") : Color(hex: "E4E7EB")
    }

    /// Lower stop of the canvas gradient.
    static func canvasLow(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "15191D") : Color(hex: "F2F4F6")
    }

    /// Opaque card (Reduce Transparency and pre-glass fallbacks).
    static func cardOpaque(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "1C2228") : Color.white
    }

    /// Quiet tint laid over glass / material so cards read as graphite or aluminium, never loud.
    static func cardTint(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "1C2228").opacity(0.55) : Color.white.opacity(0.62)
    }

    static func elevatedFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "1C2228").opacity(0.82) : Color.white.opacity(0.94)
    }

    /// Brushed graphite (dark) / light aluminium-chrome (light) header plate, top → bottom.
    static func metalPlateStops(_ scheme: ColorScheme) -> [Color] {
        scheme == .dark
            ? [Color(hex: "3C444B"), Color(hex: "2C3339"), Color(hex: "22282D"), Color(hex: "191D21")]
            : [Color(hex: "F6F7F9"), Color(hex: "E2E6EA"), Color(hex: "D3D9DE"), Color(hex: "C3CAD1")]
    }

    /// Soft light/dark streaks across the width — the anisotropic reflection of brushed metal.
    static func metalAnisotropicBand(_ scheme: ColorScheme) -> [Color] {
        let dark = scheme == .dark
        let hi = Color.white.opacity(dark ? 0.05 : 0.32)
        let lo = Color.black.opacity(dark ? 0.10 : 0.045)
        return [lo, hi, Color.clear, hi.opacity(0.6), lo.opacity(0.8), hi.opacity(0.5)]
    }

    /// Tilt rim light on plate contours — barely there; tilt is a subtle detail, not an effect.
    static func metalRimIntensity(_ scheme: ColorScheme) -> Double {
        scheme == .dark ? 0.07 : 0.2
    }

    /// Income on metal plates (Overview / Month summary / By day / share PNG).
    /// Tuned to the same emerald family as `income` (`#3ECF7A` / `#1A6B3C`), not a mint
    /// wash — ≥4.5:1 on plate stops and sheen-worst `#4A5157` / `#C3CAD1`.
    static func metalIncome(_ scheme: ColorScheme, increased: Bool? = nil) -> Color {
        metalSemantic(
            scheme,
            dark: "5AE08A",
            light: "145A32",
            darkIncreased: "6FE0A0",
            lightIncreased: "0F4828",
            increased: increased
        )
    }

    /// Expense on metal plates (Overview / Month summary / share / daily bars).
    /// Same crimson family as glass `expense` (`#EC5C5C` / `#B42318` / IC `#FF6E6E`):
    /// dark uses saturated `#FF6B6B` (not dusty-rose `#FFAEAE`) — ≥4.5:1 on plate face
    /// `#2C3339` / deeper stops; Increase Contrast lifts toward `#FF8080`.
    static func metalExpense(_ scheme: ColorScheme, increased: Bool? = nil) -> Color {
        metalSemantic(
            scheme,
            dark: "FF6B6B",
            light: "9B1C14",
            darkIncreased: "FF8080",
            lightIncreased: "681F1F",
            increased: increased
        )
    }

    /// Scheme from the view environment. Pass `increased` for ImageRenderer / share bitmaps
    /// where trait-collection contrast may not match the SwiftUI environment.
    private static func metalSemantic(
        _ scheme: ColorScheme,
        dark: String,
        light: String,
        darkIncreased: String,
        lightIncreased: String,
        increased: Bool? = nil
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let useIncreased = increased ?? (traits.accessibilityContrast == .high)
            if scheme == .dark {
                return UIColor(hexString: useIncreased ? darkIncreased : dark)
            }
            return UIColor(hexString: useIncreased ? lightIncreased : light)
        })
    }

    static func metalPrimary(_ scheme: ColorScheme, increased: Bool = false) -> Color {
        if increased {
            return scheme == .dark ? Color.white : Color(hex: "0A0C0E")
        }
        return scheme == .dark ? .white : Color(hex: "111417")
    }

    /// Text and ink on metal plates (≥4.5:1 incl. the sheen streak; bars ≥3:1).
    static func metalSecondary(_ scheme: ColorScheme, increased: Bool = false) -> Color {
        if increased {
            return scheme == .dark ? Color(hex: "F2F5F7") : Color(hex: "2A3137")
        }
        return scheme == .dark ? Color(hex: "DDE3E8") : Color(hex: "3F474E")
    }

    /// Recessed floor of the engraved logo — a shade below the plate, same metal family.
    static func engravedFloor(_ scheme: ColorScheme, strong: Bool) -> [Color] {
        if scheme == .dark {
            return strong
                ? [Color(hex: "07090A"), Color(hex: "101315")]
                : [Color(hex: "101316"), Color(hex: "1C2125")]
        }
        return strong
            ? [Color(hex: "7E8891"), Color(hex: "97A0A8")]
            : [Color(hex: "9EA7AF"), Color(hex: "B7BFC6")]
    }

    /// Inner bevel: dark top fading to a thin light rim along the bottom edge.
    static func metalBevel(_ scheme: ColorScheme) -> [Color] {
        let dark = scheme == .dark
        return [
            Color.black.opacity(dark ? 0.25 : 0.06),
            Color.clear,
            Color.clear,
            Color.white.opacity(dark ? 0.30 : 0.95),
        ]
    }

    /// Mic plate, center → rim. Light stays in the same aluminium family as
    /// `metalPlateStops` (header) - only a touch deeper at the rim, never charcoal.
    static func micPlateStops(_ scheme: ColorScheme) -> [Color] {
        scheme == .dark
            ? [Color(hex: "3A434B"), Color(hex: "1E2429"), Color(hex: "0E1114")]
            : [Color(hex: "F2F4F7"), Color(hex: "E2E6EA"), Color(hex: "C9D0D7")]
    }

    static func micGlyph(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "ECF2F6") : Color(hex: "15191D")
    }

    /// Toolbar / lock / cancel chrome fill - same metal family as the Home header plate.
    /// Light is mid-plate aluminium (`#E2E6EA`), not bright white glass or dark gray.
    static func chromeControlFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "2C3339") : Color(hex: "E2E6EA")
    }

    /// Slightly deeper chrome for pressed / emphasized secondary controls on light metal.
    static func chromeControlFillPressed(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "22282D") : Color(hex: "D3D9DE")
    }

    static func chromeRing(_ scheme: ColorScheme) -> AngularGradient {
        let hi = Color.white.opacity(scheme == .dark ? 0.85 : 0.95)
        // Light rim stays near header plate mid-stops (`#C3CAD1`), not charcoal.
        let lo = Color(hex: scheme == .dark ? "5C666F" : "C3CAD1")
        return AngularGradient(colors: [hi, lo, hi.opacity(0.7), lo, hi], center: .center)
    }

    static func labelSecondary(_ scheme: ColorScheme, increased: Bool = false) -> Color {
        if increased {
            return scheme == .dark ? Color.white.opacity(0.82) : Color(hex: "3A3A3C")
        }
        return Color.secondary
    }

    static func labelTertiary(_ scheme: ColorScheme, increased: Bool = false) -> Color {
        if increased {
            return scheme == .dark ? Color.white.opacity(0.70) : Color(hex: "48484A")
        }
        return scheme == .dark ? Color.secondary.opacity(0.85) : Color(hex: "636366")
    }

    /// Income / expense ink. When Differentiate Without Color is on, stay on primary and
    /// rely on +/−, arrows, and spoken labels (Guitar Wiz / ADA Inclusivity pattern).
    static func moneyInk(isIncome: Bool, differentiateWithoutColor: Bool) -> Color {
        if differentiateWithoutColor { return Color.primary }
        return isIncome ? income : expense
    }

    /// Metal-plate income / expense; same DwC rule as `moneyInk`.
    /// Pass `increased` from `@Environment(\.colorSchemeContrast)` so Month summary share
    /// PNGs and in-app metal cards stay in lockstep with Increase Contrast.
    static func metalMoneyInk(
        isIncome: Bool,
        scheme: ColorScheme,
        differentiateWithoutColor: Bool,
        increased: Bool = false
    ) -> Color {
        if differentiateWithoutColor { return metalPrimary(scheme, increased: increased) }
        return isIncome
            ? metalIncome(scheme, increased: increased)
            : metalExpense(scheme, increased: increased)
    }

    /// SF Symbol that is not color-only: down-left = income, up-right = expense.
    static func moneyKindSymbol(isIncome: Bool) -> String {
        isIncome ? "arrow.down.left" : "arrow.up.right"
    }

    static func hairline(_ scheme: ColorScheme, increased: Bool = false) -> Color {
        if increased {
            return scheme == .dark ? Color.white.opacity(0.42) : Color.black.opacity(0.28)
        }
        return scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
    }

    /// QuietConfirm / glass rims: thicker stroke when Increase Contrast is on.
    static func quietBorderWidth(increased: Bool) -> CGFloat {
        increased ? 1.5 : borderWidth
    }

    static func quietConfirmTitle(_ scheme: ColorScheme, increased: Bool) -> Color {
        if increased {
            return scheme == .dark ? Color.white : Color(hex: "0B0D0F")
        }
        return Color.primary
    }

    static func quietConfirmBody(_ scheme: ColorScheme, increased: Bool) -> Color {
        if increased {
            return metalSecondary(scheme)
        }
        return Color.secondary
    }

    static func selectionStroke(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? AppTheme.accent.opacity(0.55) : AppTheme.accent.opacity(0.70)
    }

    static func trackFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.primary.opacity(0.10) : Color.black.opacity(0.06)
    }

    static func trackValue(
        _ scheme: ColorScheme,
        emphasized: Bool = false,
        differentiateWithoutColor: Bool = false
    ) -> Color {
        if emphasized {
            if differentiateWithoutColor {
                return Color.primary.opacity(scheme == .dark ? 0.88 : 0.72)
            }
            // Full semantic ink — opacity wash was dropping Overview/Home tracks below AA.
            return AppTheme.expense
        }
        return AppTheme.accent.opacity(scheme == .dark ? 0.55 : 0.65)
    }

    /// Subtle rim — no heavy multi-stop glow.
    static func glassStroke(_ scheme: ColorScheme) -> LinearGradient {
        if scheme == .dark {
            return LinearGradient(
                colors: [Color.white.opacity(0.20), Color.white.opacity(0.05)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [Color.white.opacity(0.92), Color.black.opacity(0.06)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func continuousRect(_ radius: CGFloat = radiusControl) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }
}

/// Critically damped press — scale + opacity, no bounce clutter.
struct QuietPressButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.97
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? pressedScale : 1))
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(
                reduceMotion ? .easeOut(duration: 0.12) : AppTheme.springPress,
                value: configuration.isPressed
            )
    }
}

extension View {
    func quietPress(scale: CGFloat = 0.97) -> some View {
        buttonStyle(QuietPressButtonStyle(pressedScale: scale))
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (a, r, g, b) = (255, (int >> 16) & 0xff, (int >> 8) & 0xff, int & 0xff)
        case 8:
            (a, r, g, b) = ((int >> 24) & 0xff, (int >> 16) & 0xff, (int >> 8) & 0xff, int & 0xff)
        default:
            (a, r, g, b) = (255, 44, 44, 46)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

extension UIColor {
    convenience init(hexString: String) {
        var int: UInt64 = 0
        Scanner(string: hexString).scanHexInt64(&int)
        self.init(
            red: CGFloat((int >> 16) & 0xff) / 255,
            green: CGFloat((int >> 8) & 0xff) / 255,
            blue: CGFloat(int & 0xff) / 255,
            alpha: 1
        )
    }
}

// MARK: - Atmosphere

/// Quiet graphite / aluminium canvas behind every screen.
struct MetalCanvasBackground: View {
    @Environment(\.colorScheme) private var scheme
    /// When true, paint under the floating tab bar so Liquid Glass blurs continuous
    /// metal instead of a hard cut to the window background (ghost/banding).
    /// Default false keeps sheet / non-tab surfaces on the pre-iOS-26 inset path;
    /// tab roots opt in via `liquidScreen` / `metalListScreen` / History.
    var extendUnderTabBar: Bool = false

    var body: some View {
        LinearGradient(
            colors: [AppTheme.canvas(scheme), AppTheme.canvasLow(scheme)],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea(edges: extendUnderTabBar ? .all : [.top, .horizontal])
    }
}

/// Anisotropic brushing: fine vertical grain plus longer fibers, deterministic so it never shimmers.
struct BrushedMetalTexture: View {
    var dark: Bool
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Canvas { context, size in
            let hairline = 1 / max(displayScale, 1)
            let grainBase: Double = dark ? 0.010 : 0.014
            let grainSpan: Double = dark ? 0.018 : 0.022
            var x: CGFloat = 0
            var index = 0
            while x < size.width {
                let noise = BrushedMetalTexture.noise(index)
                let alpha: Double = grainBase + noise * grainSpan
                let tone: Color = noise > 0.52 ? .white : .black
                context.fill(
                    Path(CGRect(x: x, y: 0, width: hairline, height: size.height)),
                    with: .color(tone.opacity(alpha))
                )
                x += 1
                index += 1
            }
            let fiberAlpha: Double = dark ? 0.03 : 0.045
            for fiber in 0..<90 {
                let nx = BrushedMetalTexture.noise(fiber * 3 + 7)
                let ny = BrushedMetalTexture.noise(fiber * 5 + 11)
                let nl = BrushedMetalTexture.noise(fiber * 7 + 13)
                let length = size.height * CGFloat(0.15 + nl * 0.5)
                let rect = CGRect(
                    x: size.width * CGFloat(nx),
                    y: (size.height - length) * CGFloat(ny),
                    width: hairline,
                    height: length
                )
                let tone: Color = fiber % 3 == 0 ? .black : .white
                context.fill(Path(rect), with: .color(tone.opacity(fiberAlpha * (0.5 + nl))))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func noise(_ index: Int) -> Double {
        let seed = sin(Double(index) * 12.9898) * 43758.5453
        return seed - seed.rounded(.down)
    }
}

/// The shared brushed metal: plate gradient, quiet grain, anisotropic streaks and the
/// tilt sheen (one `MetalTiltMotion` feed). Opaque in every mode, so Reduce Transparency
/// changes nothing; Increase Contrast drops the grain to keep text on it crisp.
/// Light lives only on the contour (`MetalRimLight` via `metalPlateEdges`), never on the face.
struct MetalSurface: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            LinearGradient(
                colors: AppTheme.metalPlateStops(scheme),
                startPoint: .top,
                endPoint: .bottom
            )
            if contrast != .increased {
                LinearGradient(
                    colors: AppTheme.metalAnisotropicBand(scheme),
                    startPoint: .leading,
                    endPoint: .trailing
                )
                BrushedMetalTexture(dark: dark)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct MetalPlateEdges<S: Shape>: ViewModifier {
    let shape: S
    let rimLight: Bool
    let cropTop: CGFloat
    @Environment(\.colorScheme) private var scheme

    /// Room for the outer stroke's outside half, which `drawingGroup` would otherwise crop.
    private static var strokeRoom: CGFloat { 1 }

    func body(content: Content) -> some View {
        let outerEdge: Double = scheme == .dark ? 0.55 : 0.16
        let room: Edge.Set = cropTop > 0 ? [.horizontal, .bottom] : .all
        content
            .clipShape(shape)
            .overlay {
                shape
                    .stroke(LinearGradient(
                        colors: AppTheme.metalBevel(scheme),
                        startPoint: .top,
                        endPoint: .bottom
                    ), lineWidth: 1)
                    .padding(1)
            }
            .overlay {
                shape.stroke(Color.black.opacity(outerEdge), lineWidth: 0.75)
            }
            .padding(.top, -cropTop)
            // Static metal is flattened into one texture, so scrolling composites a bitmap
            // instead of re-running the clip, gradients and grain; only the rim light moves.
            .padding(room, Self.strokeRoom)
            .drawingGroup()
            .padding(room, -Self.strokeRoom)
            .overlay {
                if rimLight {
                    MetalRimLight(shape: shape, intensity: AppTheme.metalRimIntensity(scheme))
                }
            }
    }
}

extension View {
    /// Clips to `shape` and adds the metal bevel (dark top, light bottom rim), the tilt rim light
    /// and a thin outer edge. `content` must be plain drawing (gradients, Canvas): it is
    /// rasterized with `drawingGroup`, which cannot host materials, glass or UIKit views.
    /// `cropTop` points are cut off the top edge, strokes included, for plates that continue
    /// above their visible part.
    func metalPlateEdges<S: Shape>(_ shape: S, rimLight: Bool = true, cropTop: CGFloat = 0) -> some View {
        modifier(MetalPlateEdges(shape: shape, rimLight: rimLight, cropTop: cropTop))
    }
}

/// Home header plate: purely decorative, sits behind the navbar row and balance.
/// `bleed` is the part laid out above the header: the metal covers the visible span
/// (header plus status bar), the rest is the plate's top tone so overscroll never shows a gap.
struct MetalHeaderPlate: View {
    var corner: CGFloat = 24
    var bleed: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    /// Short grain strip stretched over the bleed: the grain is vertical, so stretching keeps it
    /// continuous with the visible plate at a fraction of a full-height texture's memory.
    private static let grainStrip: CGFloat = 96

    /// Plate top tone + streaks + stretched grain, seen only while Home is pulled down.
    private var overscrollMetal: some View {
        ZStack(alignment: .bottom) {
            Rectangle().fill(AppTheme.metalPlateStops(scheme)[0])
            if contrast != .increased {
                LinearGradient(
                    colors: AppTheme.metalAnisotropicBand(scheme),
                    startPoint: .leading,
                    endPoint: .trailing
                )
                GeometryReader { geo in
                    BrushedMetalTexture(dark: scheme == .dark)
                        .frame(height: Self.grainStrip)
                        .scaleEffect(x: 1, y: geo.size.height / Self.grainStrip, anchor: .bottom)
                        .frame(height: geo.size.height, alignment: .bottom)
                }
            }
        }
    }

    /// Covers the status bar / Dynamic Island band above the header.
    private static let statusBand: CGFloat = 64
    /// The visible plate is drawn this much taller and cropped, so its bevel and edge strokes
    /// never draw a line where it meets the overscroll metal.
    private static let seam: CGFloat = 8
    private static let shadowRadius: CGFloat = 14
    private static let shadowY: CGFloat = 6
    /// Room around the shadow shape so `drawingGroup` keeps the whole blur.
    private static let shadowRoom: CGFloat = 40

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            bottomLeadingRadius: corner,
            bottomTrailingRadius: corner,
            style: .continuous
        )
    }

    var body: some View {
        GeometryReader { geo in
            let span = max(1, min(geo.size.height, geo.size.height - bleed + Self.statusBand))
            // Only the visible span is clipped, shadowed and lit; the bleed above is plain fills
            // that stay off screen until Home is pulled down.
            VStack(spacing: 0) {
                overscrollMetal
                    .frame(height: max(0, geo.size.height - span))
                visiblePlate(span: span)
                    .background { plateShadow }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func visiblePlate(span: CGFloat) -> some View {
        MetalSurface()
            .frame(height: span + Self.seam)
            .metalPlateEdges(shape, rimLight: false, cropTop: Self.seam)
            .overlay {
                // Rim only on the visible contour; fades out before the screen's top edge.
                MetalRimLight(shape: shape, intensity: AppTheme.metalRimIntensity(scheme))
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .white, location: 0.45),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .drawingGroup()
            }
    }

    /// Static shadow under the visible plate, rasterized once: a live shadow over the plate
    /// re-rendered offscreen on every scroll frame and every tilt sample.
    private var plateShadow: some View {
        let shadowOpacity: Double = scheme == .dark ? 0.5 : 0.14
        return shape
            .fill(Color.black)
            .shadow(color: Color.black.opacity(shadowOpacity), radius: Self.shadowRadius, y: Self.shadowY)
            .padding([.horizontal, .bottom], Self.shadowRoom)
            .drawingGroup()
            .padding([.horizontal, .bottom], -Self.shadowRoom)
    }
}

/// Metal card for list rows (Stats Overview / By day): same metal as the Home header.
/// Put text on it with the `metal*` tokens, which keep WCAG AA on every part of the plate.
struct MetalCardBackground: View {
    var corner: CGFloat = AppTheme.cornerMedium

    var body: some View {
        MetalSurface()
            .metalPlateEdges(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// CheckMoney check (asset `BrandMarkGlyph`, traced from the app icon) engraved into the
/// header metal: recessed floor, inner shadow from the top-left, light rim along bottom/right.
/// Drawn opaque on the plate, so Reduce Transparency changes nothing; Increase Contrast deepens it.
///
/// `exportSafe` drops blur / `destinationOut` / `drawingGroup` — those Metal offscreen passes
/// often yield a blank bitmap inside `ImageRenderer` (Stats PNG export).
struct BrandMark: View {
    var size: CGFloat = 30
    /// Flat engraved glyph for share PNG / ImageRenderer (same silhouette, no Metal flatten).
    var exportSafe: Bool = false
    private static let rasterRoom: CGFloat = 4
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        let strong = contrast == .increased
        let depth = size / 22
        let rim: Double = dark ? (strong ? 0.5 : 0.34) : (strong ? 1.0 : 0.95)
        let shade: Double = dark ? (strong ? 0.95 : 0.85) : (strong ? 0.65 : 0.5)
        let floor = LinearGradient(
            colors: AppTheme.engravedFloor(scheme, strong: strong),
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        Group {
            if exportSafe {
                // Same engraving silhouette without blur / destinationOut / drawingGroup.
                ZStack {
                    glyph
                        .foregroundStyle(Color.white.opacity(rim * 0.85))
                        .offset(x: 0.55 * depth, y: 0.65 * depth)
                    glyph
                        .foregroundStyle(Color.black.opacity(shade * 0.55))
                        .offset(x: -0.35 * depth, y: -0.4 * depth)
                    glyph
                        .foregroundStyle(floor)
                }
                .frame(width: size, height: size)
            } else {
                ZStack {
                    glyph
                        .foregroundStyle(Color.white.opacity(rim))
                        .offset(x: 0.6 * depth, y: 0.7 * depth)
                    glyph
                        .foregroundStyle(floor)
                    Rectangle()
                        .fill(Color.black.opacity(shade))
                        .mask {
                            ZStack {
                                Rectangle()
                                glyph
                                    .offset(x: 1.1 * depth, y: 1.3 * depth)
                                    .blendMode(.destinationOut)
                            }
                            .compositingGroup()
                        }
                        .blur(radius: 0.5)
                        .mask { glyph }
                }
                .frame(width: size, height: size)
                // Masks, blur and destinationOut are offscreen passes; flattened once they scroll as
                // a bitmap. Room keeps the rim offset and blur from being cropped.
                .padding(Self.rasterRoom)
                .drawingGroup()
                .padding(-Self.rasterRoom)
            }
        }
        .accessibilityHidden(true)
    }

    private var glyph: some View {
        Image("BrandMarkGlyph")
            .resizable()
            .renderingMode(.template)
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

struct AtmosphereBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            MetalCanvasBackground()
            // Soft depth layer — one accent wash, no purple clutter.
            RadialGradient(
                colors: [
                    AppTheme.accent.opacity(scheme == .dark ? 0.11 : 0.055),
                    .clear,
                ],
                center: UnitPoint(x: 0.12, y: -0.02),
                startRadius: 8,
                endRadius: 420
            )
            // Second quieter veil for material stacking.
            RadialGradient(
                colors: [
                    Color.primary.opacity(scheme == .dark ? 0.04 : 0.02),
                    .clear,
                ],
                center: UnitPoint(x: 0.92, y: 0.95),
                startRadius: 10,
                endRadius: 280
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Glass surfaces (iOS 26 Liquid Glass + dual-path)

/// Quiet glass card: Liquid Glass on iOS 26, material before that, opaque with Reduce Transparency.
struct GlassCardBackground: View {
    var corner: CGFloat = AppTheme.radiusGroup
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = AppTheme.continuousRect(corner)
        ZStack {
            if reduceTransparency {
                shape.fill(AppTheme.cardOpaque(scheme))
            } else {
                glassLayer(shape)
            }
        }
        .overlay {
            if contrast == .increased {
                shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.45 : 0.35), lineWidth: AppTheme.borderWidth)
            } else {
                shape.strokeBorder(AppTheme.glassStroke(scheme), lineWidth: 0.75)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func glassLayer(_ shape: RoundedRectangle) -> some View {
        if #available(iOS 26.0, *) {
            shape
                .fill(AppTheme.cardTint(scheme))
                .glassEffect(.regular, in: shape)
        } else {
            shape
                .fill(.ultraThinMaterial)
                .overlay { shape.fill(AppTheme.cardTint(scheme)) }
        }
    }
}

/// Row fill for inset-grouped List/Form: the list clips section corners, so rows join into one card.
struct GlassRowFill: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            if reduceTransparency {
                Rectangle().fill(AppTheme.cardOpaque(scheme))
            } else {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay { Rectangle().fill(AppTheme.cardTint(scheme)) }
            }
        }
        .overlay {
            if contrast == .increased {
                Rectangle().strokeBorder(
                    AppTheme.hairline(scheme, increased: true),
                    lineWidth: AppTheme.quietBorderWidth(increased: true)
                )
            }
        }
    }
}

/// Round 44×44 glass navbar button (Home: Finances / Settings / Add).
struct GlassCircleButton: View {
    let systemImage: String
    let label: String
    var value: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            GlassCircleGlyph(systemImage: systemImage)
        }
        .buttonStyle(QuietPressButtonStyle(pressedScale: 0.94))
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityInputLabels([label])
        .frame(minWidth: AppTheme.touchMin, minHeight: AppTheme.touchMin)
    }
}

/// Same 44×44 glass circle as `GlassCircleButton`, opening a menu.
struct GlassCircleMenu<Content: View>: View {
    let systemImage: String
    let label: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        Menu {
            content()
        } label: {
            GlassCircleGlyph(systemImage: systemImage)
        }
        .menuStyle(.button)
        .buttonStyle(QuietPressButtonStyle(pressedScale: 0.94))
        .accessibilityLabel(label)
    }
}

private struct GlassCircleGlyph: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(AppTheme.accent)
            .frame(width: AppTheme.touchMin, height: AppTheme.touchMin)
            .background { GlassCircleBackground() }
            .contentShape(Circle())
    }
}

private struct GlassCircleBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            if reduceTransparency {
                Circle().fill(AppTheme.chromeControlFill(scheme))
            } else {
                glassLayer
            }
        }
        .overlay {
            if contrast == .increased {
                Circle().strokeBorder(Color.primary.opacity(scheme == .dark ? 0.45 : 0.35), lineWidth: AppTheme.borderWidth)
            } else {
                Circle().strokeBorder(AppTheme.glassStroke(scheme), lineWidth: 0.75)
            }
        }
    }

    @ViewBuilder
    private var glassLayer: some View {
        // Light: metal mid-stop fill (matches header plate). Dark keeps quiet glass tint.
        if #available(iOS 26.0, *) {
            Circle()
                .fill(
                    scheme == .light
                        ? AppTheme.chromeControlFill(scheme).opacity(0.92)
                        : AppTheme.cardTint(scheme)
                )
                .glassEffect(.regular, in: Circle())
        } else if scheme == .light {
            Circle()
                .fill(AppTheme.chromeControlFill(scheme))
        } else {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay { Circle().fill(AppTheme.cardTint(scheme)) }
        }
    }
}

/// Grouped-section surface on quiet glass. Prefer Form/List when possible.
struct GlassPanel<Content: View>: View {
    var padding: CGFloat = 16
    /// Prefer `radiusGroup` (16) to match system insetGrouped sections.
    var corner: CGFloat = AppTheme.radiusGroup
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GlassCardBackground(corner: corner)
            }
    }
}

struct GlassFieldBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minHeight: AppTheme.touchMin)
            .background {
                AppTheme.continuousRect(AppTheme.radiusControl)
                    .fill(Color(.tertiarySystemFill))
            }
    }
}

extension View {
    func glassField() -> some View {
        modifier(GlassFieldBackground())
    }

    /// Metal canvas behind scroll content («19 fixed»).
    /// Canvas runs under the floating bar so glass stays quiet; includes `tabRootScrollFit`.
    func liquidScreen() -> some View {
        background { MetalCanvasBackground(extendUnderTabBar: true) }
            .scrollContentBackground(.hidden)
            .tabRootScrollFit()
    }

    /// Same canvas for List/Form screens; pair with `GlassRowFill` / `ListRowGlassBackground` rows.
    /// Extends under the bar and applies `tabRootScrollFit` so last section cards
    /// (Settings hub, Accounts, sheets, …) fully clear bottom chrome without clipping.
    func metalListScreen() -> some View {
        scrollContentBackground(.hidden)
            .background { MetalCanvasBackground(extendUnderTabBar: true) }
            .tabRootScrollFit()
    }

    /// Bottom clearance + no soft-edge banding (floating tab bar, fullScreenCover, sheets).
    /// Prefer via `liquidScreen` / `metalListScreen`; call directly on ScrollView/List
    /// that do not use those helpers (History empty/list, custom sheets).
    func tabRootScrollFit() -> some View {
        modifier(TabRootScrollFitModifier())
    }

    /// Keep system nav bar visible (HIG); soft edge only on iOS 26+.
    func quietTopScrollEdge() -> some View {
        modifier(QuietTopScrollEdge())
    }

    /// Home draws its own metal under the status bar, so the system top edge effect stays off.
    func homeTopScrollEdge() -> some View {
        modifier(HomeTopScrollEdge())
    }

    /// Opaque nav chrome for tab roots with saturated scroll content (Stats chart bars).
    /// Hides the iOS 26 soft top edge so red bars do not ghost under the large-title blur.
    func opaqueNavScrollEdge() -> some View {
        modifier(OpaqueNavScrollEdge())
    }
}

/// Floating tab bar / soft bottom scroll edge on iOS 26 clips last Form section cards
/// and ghosts against glass. Hide that edge and add Dynamic Type–scaled clearance so
/// the last section background scrolls fully into view on tabs, covers, and sheets.
private struct TabRootScrollFitModifier: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var clearance: CGFloat = AppTheme.tabBarContentClearance

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .scrollEdgeEffectHidden(true, for: .bottom)
                .contentMargins(.bottom, clearance, for: .scrollContent)
        } else {
            content
                .safeAreaPadding(.bottom, clearance)
        }
    }
}

/// Soft top scroll edge on iOS 26+; earlier OS keeps the standard navigation bar.
struct QuietTopScrollEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content.toolbarBackground(.visible, for: .navigationBar)
        }
    }
}

struct HomeTopScrollEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}

/// Visible toolbar + no soft top edge: saturated marks (Stats bars) stay clipped
/// below the large title instead of bleeding through Liquid Glass blur.
struct OpaqueNavScrollEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .scrollEdgeEffectHidden(true, for: .top)
                .toolbarBackground(.visible, for: .navigationBar)
        } else {
            content.toolbarBackground(.visible, for: .navigationBar)
        }
    }
}

/// Shared empty state inside quiet glass (Home / Stats / ledger sheets).
struct QuietEmptyPanel: View {
    let title: String
    let systemImage: String
    var description: String? = nil

    var body: some View {
        GlassPanel(padding: 28, corner: AppTheme.cornerMedium) {
            Group {
                if let description, !description.isEmpty {
                    ContentUnavailableView(
                        title,
                        systemImage: systemImage,
                        description: Text(description)
                    )
                } else {
                    ContentUnavailableView(title, systemImage: systemImage)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

extension View {
    // Keep chip/surface helpers grouped after liquid helpers above.

    func glassChip(selected: Bool) -> some View {
        modifier(GlassChipBackground(selected: selected))
    }

    /// Same chip, but the selected fill is one shared shape that glides between chips.
    func glassChip(selected: Bool, glideIn namespace: Namespace.ID, groupId: String) -> some View {
        modifier(GlidingGlassChipBackground(selected: selected, namespace: namespace, groupId: groupId))
    }

    func quietInteractiveGlassCircle(listening: Bool = false, diameter: CGFloat = 112) -> some View {
        modifier(QuietInteractiveGlassCircle(listening: listening, diameter: diameter))
    }

    func quietGlassSurface(corner: CGFloat, interactive: Bool = false) -> some View {
        modifier(QuietGlassSurface(corner: corner, interactive: interactive))
    }
}

/// Metal mic plate with a chrome ring; listening swaps the ring to a soft teal.
private struct QuietInteractiveGlassCircle: ViewModifier {
    var listening: Bool
    var diameter: CGFloat = 112
    @Environment(\.colorScheme) private var scheme

    private var micSheen: Double { scheme == .dark ? 0.04 : 0.09 }
    private var shadowRoom: CGFloat { diameter * (36.0 / 112.0) }
    private var gradientEnd: CGFloat { diameter * (62.0 / 112.0) }
    private var ringWidth: CGFloat { diameter >= 100 ? 3 : 2.5 }

    func body(content: Content) -> some View {
        content
            .foregroundStyle(AppTheme.micGlyph(scheme))
            .frame(width: diameter, height: diameter)
            .background {
                ZStack {
                    // Static shadow caster under the opaque plate, rasterized once, so the
                    // tilting sheen never re-renders the blur.
                    Circle()
                        .fill(Color.black)
                        // Keep `.shadow` and `.drawingGroup` within a few lines for home-perf-selftest.
                        .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.12), radius: diameter * (12.0 / 112.0), y: diameter * (6.0 / 112.0))
                        .padding(shadowRoom)
                        .drawingGroup()
                        .padding(-shadowRoom)
                    Circle()
                        .fill(RadialGradient(
                            colors: AppTheme.micPlateStops(scheme),
                            center: UnitPoint(x: 0.42, y: 0.36),
                            startRadius: max(1, diameter * (2.0 / 112.0)),
                            endRadius: gradientEnd
                        ))
                        .overlay {
                            MetalConicSheen(intensity: micSheen)
                        }
                        .drawingGroup()
                }
            }
            .overlay {
                if listening {
                    Circle()
                        .strokeBorder(AppTheme.accent, lineWidth: ringWidth)
                        .shadow(color: AppTheme.accent.opacity(0.45), radius: 8)
                } else {
                    Circle()
                        .strokeBorder(AppTheme.chromeRing(scheme), lineWidth: ringWidth)
                }
            }
    }
}

private struct QuietGlassSurface: ViewModifier {
    var corner: CGFloat
    var interactive: Bool

    func body(content: Content) -> some View {
        content.background {
            GlassCardBackground(corner: corner)
        }
    }
}

private struct GlassChipBackground: ViewModifier {
    var selected: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = AppTheme.continuousRect(AppTheme.radiusControl)
        content
            .background {
                shape.fill(
                    selected
                        ? AppTheme.accent.opacity(scheme == .dark ? 0.22 : 0.14)
                        : Color(.secondarySystemFill)
                )
            }
            .overlay {
                shape.strokeBorder(
                    selected ? AppTheme.selectionStroke(scheme) : Color.clear,
                    lineWidth: selected ? AppTheme.borderWidth : 0
                )
            }
    }
}

private struct GlidingGlassChipBackground: ViewModifier {
    var selected: Bool
    var namespace: Namespace.ID
    var groupId: String
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = AppTheme.continuousRect(AppTheme.radiusControl)
        content
            .background {
                if selected {
                    shape
                        .fill(AppTheme.accent.opacity(scheme == .dark ? 0.22 : 0.14))
                        .overlay {
                            shape.strokeBorder(AppTheme.selectionStroke(scheme), lineWidth: AppTheme.borderWidth)
                        }
                        .matchedGeometryEffect(id: groupId, in: namespace)
                } else {
                    shape.fill(Color(.secondarySystemFill))
                }
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Compact brand CTA — soft teal fill, teal label, continuous radius (one brand shade).
struct BrandPrimaryButtonStyle: ButtonStyle {
    var isDestructive: Bool = false
    /// Quieter secondary (same shape/height/radius as primary).
    var secondary: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let ink = isDestructive ? AppTheme.expense : AppTheme.accent
        let baseFill: Color = {
            if isDestructive {
                return AppTheme.expense.opacity(configuration.isPressed ? 0.28 : 0.18)
            }
            if secondary {
                return AppTheme.accent.opacity(configuration.isPressed ? 0.14 : 0.10)
            }
            return configuration.isPressed ? AppTheme.accentSoftFillPressed : AppTheme.accentSoftFill
        }()
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity)
            .frame(minHeight: AppTheme.buttonHeightPrimary)
            .padding(.vertical, 2)
            .background {
                RoundedRectangle(cornerRadius: AppTheme.radiusControl, style: .continuous)
                    .fill(baseFill)
            }
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(AppTheme.springPress, value: configuration.isPressed)
    }
}

/// Primary / secondary actions — brand teal soft fill (never blue / dark green).
struct GlassActionButton: View {
    let title: String
    var systemImage: String? = nil
    var isDestructive: Bool = false
    /// When false, uses a quieter secondary brand style (same geometry).
    var prominent: Bool = true
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(BrandPrimaryButtonStyle(
            isDestructive: isDestructive,
            secondary: !prominent
        ))
    }
}

struct CategoryGlyph: View {
    let symbolName: String
    let colorHex: String
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(.secondarySystemFill))
                .frame(width: size, height: size)
            Image(systemName: symbolName)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(.primary)
                .symbolRenderingMode(.hierarchical)
        }
    }
}

struct QuietSectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(nil)
    }
}

/// Shared sheet toolbar actions: plain Close/Cancel (accent tint), semibold Save,
/// bordered quiet chip (prefer `.cancel` + `disabled` for Reset so it matches Close).
struct AppSheetToolbarButton: View {
    enum Role {
        case cancel
        case confirm
        case bordered
    }

    let title: String
    var role: Role = .cancel
    var disabled: Bool = false
    let action: () -> Void

    init(
        _ title: String,
        role: Role = .cancel,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.role = role
        self.disabled = disabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(role == .confirm ? .body.weight(.semibold) : .body)
        }
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .modifier(AppSheetToolbarChrome(role: role))
    }
}

private struct AppSheetToolbarChrome: ViewModifier {
    let role: AppSheetToolbarButton.Role

    func body(content: Content) -> some View {
        switch role {
        case .cancel, .confirm:
            content
        case .bordered:
            content
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background {
                    AppTheme.continuousRect(AppTheme.radiusControl)
                        .strokeBorder(Color.secondary.opacity(0.45), lineWidth: AppTheme.borderWidth)
                }
        }
    }
}

/// Segmented picker with the same vertical footprint as Expense/Income chips.
struct AppSheetSegmentedPicker<SelectionValue: Hashable, Content: View>: View {
    @Binding var selection: SelectionValue
    @ViewBuilder var content: () -> Content

    var body: some View {
        Picker(selection: $selection) {
            content()
        } label: {
            EmptyView()
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(minHeight: AppTheme.sheetControlHeight)
        .controlSize(.large)
    }
}

struct ListRowGlassBackground: View {
    var body: some View {
        GlassRowFill()
    }
}

extension View {
    func themeSecondary() -> some View {
        modifier(ThemeSecondaryForeground())
    }

    func themeTertiary() -> some View {
        modifier(ThemeTertiaryForeground())
    }

    /// Decimal / number pads have no Return key. Adds interactive scroll-dismiss
    /// plus a keyboard toolbar «Готово» / Done / Гатова (`common.done`).
    /// Prefer `checkMoneyFormKeyboard` when the form has multiple text fields.
    func checkMoneyDecimalKeyboardDismiss() -> some View {
        modifier(CheckMoneyDecimalKeyboardDismiss())
    }

    /// Focus-chain keyboard toolbar: previous / next / «Далее» / «Готово».
    /// Use with `@FocusState` + `.focused($focus, equals:)` on each field.
    /// Pass `orderedFields` in tab order (name → amount → note, …).
    func checkMoneyFormKeyboard<Field: Hashable>(
        focus: FocusState<Field?>.Binding,
        orderedFields: [Field]
    ) -> some View {
        modifier(CheckMoneyFormKeyboardModifier(focus: focus, orderedFields: orderedFields))
    }

    /// Extra bottom padding while the software keyboard (and its accessory bar) is
    /// visible. Use on ScrollView *content* when the form is not a system Form/List
    /// (those already avoid the keyboard). Keeps mid-form controls like category
    /// grids reachable without changing Account/Goal/Limit/Debt Form editors.
    func checkMoneyKeyboardScrollPadding() -> some View {
        modifier(CheckMoneyKeyboardScrollPadding())
    }
}

/// Shared dismiss for `.decimalPad` forms (Accounts, Add expense, Goals, Debts, …).
private struct CheckMoneyDecimalKeyboardDismiss: ViewModifier {
    @State private var keyboardOverlap: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .trackCheckMoneyKeyboardOverlap($keyboardOverlap)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                if keyboardOverlap > 0 {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(L10n.string("common.done")) {
                            CheckMoneyKeyboard.dismiss()
                        }
                    }
                }
            }
    }
}

/// Previous / Next / Done toolbar driven by `@FocusState` field order.
/// Uses `@FocusState.Binding` (not a stored `FocusState.Binding` value) so the
/// type checker stays happy under Release `wholemodule` builds.
private struct CheckMoneyFormKeyboardModifier<Field: Hashable>: ViewModifier {
    @FocusState.Binding var focus: Field?
    let orderedFields: [Field]
    @State private var keyboardOverlap: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .trackCheckMoneyKeyboardOverlap($keyboardOverlap)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                if keyboardOverlap > 0 {
                    ToolbarItemGroup(placement: .keyboard) {
                        Button {
                            moveFocus(delta: -1)
                        } label: {
                            Image(systemName: "chevron.up")
                        }
                        .disabled(!canGoPrevious)
                        .accessibilityLabel(L10n.string("keyboard.previous"))

                        Button {
                            moveFocus(delta: 1)
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .disabled(!canGoNext)
                        .accessibilityLabel(L10n.string("keyboard.next"))

                        Spacer()

                        if canGoNext {
                            Button(L10n.string("keyboard.next")) {
                                moveFocus(delta: 1)
                            }
                        }

                        Button(L10n.string("common.done")) {
                            focus = nil
                            CheckMoneyKeyboard.dismiss()
                        }
                    }
                }
            }
    }

    private var currentIndex: Int? {
        guard let current = focus else { return nil }
        return orderedFields.firstIndex(of: current)
    }

    private var canGoPrevious: Bool {
        guard let index = currentIndex else { return false }
        return index > 0
    }

    private var canGoNext: Bool {
        guard let index = currentIndex else { return false }
        return index + 1 < orderedFields.count
    }

    private func moveFocus(delta: Int) {
        focus = CheckMoneyKeyboard.advancedFocus(
            current: focus,
            orderedFields: orderedFields,
            delta: delta
        )
        if focus == nil {
            CheckMoneyKeyboard.dismiss()
        }
    }
}

enum CheckMoneyKeyboard {
    /// Hide the decimal/number pad (no Return key on those keyboards).
    @MainActor
    static func dismiss() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }

    /// How much of the key window the keyboard (+ accessory) covers from the bottom.
    /// Used when ScrollView keyboard avoidance under-shoots (sheet + contentMargins).
    @MainActor
    static func bottomOverlap(from notification: Notification) -> CGFloat {
        guard
            let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        else {
            return 0
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.first?.windows.first
        guard let window else {
            return max(0, endFrame.height)
        }
        let keyboardInWindow = window.convert(endFrame, from: nil)
        // Fully off-screen end frames mean the keyboard is hidden.
        guard keyboardInWindow.maxY > window.bounds.minY + 1 else { return 0 }
        return max(0, window.bounds.maxY - keyboardInWindow.minY)
    }

    /// Pure focus-chain step — avoids passing `FocusState.Binding` into helpers
    /// (that pattern blows up SwiftUI type checking on large views / Release).
    static func advancedFocus<Field: Hashable>(
        current: Field?,
        orderedFields: [Field],
        delta: Int
    ) -> Field? {
        guard !orderedFields.isEmpty else { return nil }
        guard let current,
              let index = orderedFields.firstIndex(of: current)
        else {
            return delta >= 0 ? orderedFields.first : orderedFields.last
        }
        let next = index + delta
        guard orderedFields.indices.contains(next) else { return nil }
        return orderedFields[next]
    }

    /// `onSubmit` helper: jump to the next field, or dismiss on the last one.
    @MainActor
    static func submitMoveNext<Field: Hashable>(
        current: Field?,
        orderedFields: [Field],
        set: (Field?) -> Void
    ) {
        let next = advancedFocus(current: current, orderedFields: orderedFields, delta: 1)
        set(next)
        if next == nil {
            dismiss()
        }
    }
}

/// Observes UIKit keyboard frame notifications and writes live bottom overlap.
/// Zero when the software keyboard is hidden (hardware keyboard, iPad external, …).
private struct CheckMoneyKeyboardOverlapTracker: ViewModifier {
    @Binding var overlap: CGFloat

    func body(content: Content) -> some View {
        content
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIResponder.keyboardWillChangeFrameNotification
                )
            ) { note in
                applyOverlap(CheckMoneyKeyboard.bottomOverlap(from: note), note: note)
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIResponder.keyboardWillHideNotification
                )
            ) { note in
                applyOverlap(0, note: note)
            }
    }

    private func applyOverlap(_ next: CGFloat, note: Notification) {
        var transaction = Transaction(animation: .easeOut(duration: 0.25))
        if let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double,
           duration > 0 {
            transaction = Transaction(animation: .easeOut(duration: duration))
        }
        withTransaction(transaction) {
            overlap = next
        }
    }
}

private extension View {
    func trackCheckMoneyKeyboardOverlap(_ overlap: Binding<CGFloat>) -> some View {
        modifier(CheckMoneyKeyboardOverlapTracker(overlap: overlap))
    }
}

/// Pads ScrollView content by the live keyboard overlap so mid-form rows
/// (category chips, …) can scroll above the accessory bar.
private struct CheckMoneyKeyboardScrollPadding: ViewModifier {
    @State private var overlap: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .trackCheckMoneyKeyboardOverlap($overlap)
            .padding(.bottom, overlap)
    }
}

private struct ThemeSecondaryForeground: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        content.foregroundStyle(
            AppTheme.labelSecondary(scheme, increased: contrast == .increased)
        )
    }
}

private struct ThemeTertiaryForeground: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        content.foregroundStyle(
            AppTheme.labelTertiary(scheme, increased: contrast == .increased)
        )
    }
}

/// Diagonal hatch over a filled track when color alone is not enough (DwC / over budget).
struct QuietTrackHatch: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 5
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                var path = Path()
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                context.stroke(
                    path,
                    with: .color(Color.primary.opacity(0.28)),
                    lineWidth: 1
                )
                x += step
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
