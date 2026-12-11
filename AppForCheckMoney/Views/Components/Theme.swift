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

    // MARK: Color — system labels + one brand accent + semantic money

    /// Single brand teal — mic teal `#5DA7A7` darkened ~9% in HSL (same hue/sat). No other green.
    static let brandHex = "539999"
    /// Light-theme ink for teal text/icons: `#539999` on white is ~3.3:1, `#2F6B6B` is ~6:1 (WCAG AA).
    static let brandInkLightHex = "2F6B6B"
    static let accent = dynamic(dark: brandHex, light: brandInkLightHex)
    /// Soft fill for primary CTAs (~0.20 opacity of brand teal).
    static let accentSoftFill = accent.opacity(0.20)
    static let accentSoftFillPressed = accent.opacity(0.28)
    /// Semantic money colors — expense red; income uses brand teal (not system green).
    /// Reds keep ≥4.5:1 on the «19 fixed» cards (`#1C2228` dark / white light).
    static let income = accent
    static let expense = dynamic(dark: "D67A7A", light: "A84444")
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
    static func dynamic(dark: String, light: String) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hexString: traits.userInterfaceStyle == .dark ? dark : light)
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
            ? [Color(hex: "3A4249"), Color(hex: "262C32"), Color(hex: "171B1F")]
            : [Color(hex: "F8F9FA"), Color(hex: "DDE2E7"), Color(hex: "C6CDD4")]
    }

    /// Mic plate, center → rim. Light uses the lighter metal (`#9AA3AB → #3A444C`).
    static func micPlateStops(_ scheme: ColorScheme) -> [Color] {
        scheme == .dark
            ? [Color(hex: "3A434B"), Color(hex: "1E2429"), Color(hex: "0E1114")]
            : [Color(hex: "B4BCC3"), Color(hex: "9AA3AB"), Color(hex: "3A444C")]
    }

    static func micGlyph(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "ECF2F6") : Color(hex: "15191D")
    }

    static func chromeRing(_ scheme: ColorScheme) -> AngularGradient {
        let hi = Color.white.opacity(scheme == .dark ? 0.85 : 0.95)
        let lo = Color(hex: scheme == .dark ? "5C666F" : "7D8790")
        return AngularGradient(colors: [hi, lo, hi.opacity(0.7), lo, hi], center: .center)
    }

    static func labelSecondary(_ scheme: ColorScheme) -> Color {
        Color.secondary
    }

    static func labelTertiary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.secondary.opacity(0.85) : Color(hex: "636366")
    }

    static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
    }

    static func selectionStroke(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? AppTheme.accent.opacity(0.55) : AppTheme.accent.opacity(0.70)
    }

    static func trackFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.primary.opacity(0.10) : Color.black.opacity(0.06)
    }

    static func trackValue(_ scheme: ColorScheme, emphasized: Bool = false) -> Color {
        if emphasized { return AppTheme.expense.opacity(scheme == .dark ? 0.80 : 0.90) }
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

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(AppTheme.springPress, value: configuration.isPressed)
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

    var body: some View {
        LinearGradient(
            colors: [AppTheme.canvas(scheme), AppTheme.canvasLow(scheme)],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

/// Fine horizontal brushing; deterministic so it never shimmers between renders.
struct BrushedMetalTexture: View {
    var dark: Bool

    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 0
            var index = 0
            while y < size.height {
                let seed = sin(Double(index) * 12.9898) * 43758.5453
                let noise = seed - seed.rounded(.down)
                let base: Double = dark ? 0.018 : 0.03
                let span: Double = dark ? 0.03 : 0.035
                let alpha: Double = base + noise * span
                let tone: Color = noise > 0.5 ? .white : .black
                context.fill(
                    Path(CGRect(x: 0, y: y, width: size.width, height: 0.6)),
                    with: .color(tone.opacity(alpha))
                )
                y += 1.4
                index += 1
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Home header plate: purely decorative, sits behind the navbar row and balance.
struct MetalHeaderPlate: View {
    var corner: CGFloat = 24
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = UnevenRoundedRectangle(
            bottomLeadingRadius: corner,
            bottomTrailingRadius: corner,
            style: .continuous
        )
        let dark = scheme == .dark
        let sheenTop: Double = dark ? 0.07 : 0.45
        let sheenBottom: Double = dark ? 0.03 : 0.12
        let sheen: [Color] = [Color.white.opacity(sheenTop), Color.clear, Color.white.opacity(sheenBottom)]
        let edge: Color = dark ? Color.white.opacity(0.12) : Color.black.opacity(0.10)
        let shadowOpacity: Double = dark ? 0.45 : 0.12
        shape
            .fill(LinearGradient(
                colors: AppTheme.metalPlateStops(scheme),
                startPoint: .top,
                endPoint: .bottom
            ))
            .overlay {
                BrushedMetalTexture(dark: dark)
                    .clipShape(shape)
            }
            .overlay {
                shape.fill(LinearGradient(colors: sheen, startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                shape.stroke(edge, lineWidth: AppTheme.borderWidth)
            }
            .shadow(color: Color.black.opacity(shadowOpacity), radius: 14, y: 6)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Compact 22×22 brand mark (replaces the «CheckMoney» wordmark on Home).
struct BrandMark: View {
    var size: CGFloat = 22

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        shape
            .fill(LinearGradient(
                colors: [Color(hex: "4A535B"), Color(hex: "1A1F24")],
                startPoint: .top,
                endPoint: .bottom
            ))
            .overlay {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(Color(hex: "ECF2F6"))
            }
            .overlay {
                shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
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
            shape.strokeBorder(AppTheme.glassStroke(scheme), lineWidth: 0.75)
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

    var body: some View {
        if reduceTransparency {
            Rectangle().fill(AppTheme.cardOpaque(scheme))
        } else {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay { Rectangle().fill(AppTheme.cardTint(scheme)) }
        }
    }
}

/// Round 44×44 glass navbar button (Home: Finances / Settings / Add).
struct GlassCircleButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: AppTheme.touchMin, height: AppTheme.touchMin)
                .background { GlassCircleBackground() }
                .contentShape(Circle())
        }
        .buttonStyle(QuietPressButtonStyle(pressedScale: 0.94))
        .accessibilityLabel(label)
    }
}

private struct GlassCircleBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if reduceTransparency {
                Circle().fill(AppTheme.cardOpaque(scheme))
            } else {
                glassLayer
            }
        }
        .overlay {
            Circle().strokeBorder(AppTheme.glassStroke(scheme), lineWidth: 0.75)
        }
    }

    @ViewBuilder
    private var glassLayer: some View {
        if #available(iOS 26.0, *) {
            Circle()
                .fill(AppTheme.cardTint(scheme))
                .glassEffect(.regular, in: Circle())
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
    func liquidScreen() -> some View {
        background { MetalCanvasBackground() }
            .scrollContentBackground(.hidden)
    }

    /// Same canvas for List/Form screens; pair with `GlassRowFill` / `ListRowGlassBackground` rows.
    func metalListScreen() -> some View {
        scrollContentBackground(.hidden)
            .background { MetalCanvasBackground() }
    }

    /// Keep system nav bar visible (HIG); soft edge only on iOS 26+.
    func quietTopScrollEdge() -> some View {
        modifier(QuietTopScrollEdge())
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

    func quietInteractiveGlassCircle(listening: Bool = false) -> some View {
        modifier(QuietInteractiveGlassCircle(listening: listening))
    }

    func quietGlassSurface(corner: CGFloat, interactive: Bool = false) -> some View {
        modifier(QuietGlassSurface(corner: corner, interactive: interactive))
    }
}

/// Metal mic plate with a chrome ring; listening swaps the ring to a soft teal.
private struct QuietInteractiveGlassCircle: ViewModifier {
    var listening: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .foregroundStyle(AppTheme.micGlyph(scheme))
            .frame(width: 112, height: 112)
            .background {
                Circle()
                    .fill(RadialGradient(
                        colors: AppTheme.micPlateStops(scheme),
                        center: UnitPoint(x: 0.42, y: 0.36),
                        startRadius: 2,
                        endRadius: 62
                    ))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.22), radius: 12, y: 6)
            }
            .overlay {
                if listening {
                    Circle()
                        .strokeBorder(AppTheme.accent, lineWidth: 3)
                        .shadow(color: AppTheme.accent.opacity(0.45), radius: 8)
                } else {
                    Circle()
                        .strokeBorder(AppTheme.chromeRing(scheme), lineWidth: 3)
                }
            }
            .overlay(alignment: .topTrailing) {
                Circle()
                    .fill(AppTheme.accent)
                    .frame(width: 9, height: 9)
                    .overlay { Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5) }
                    .offset(x: -10, y: 10)
                    .accessibilityHidden(true)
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
            .frame(height: AppTheme.buttonHeightPrimary)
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
        Button(action: action) {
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
}

/// Shared dismiss for `.decimalPad` forms (Accounts, Add expense, Goals, Debts, …).
private struct CheckMoneyDecimalKeyboardDismiss: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(L10n.string("common.done")) {
                        CheckMoneyKeyboard.dismiss()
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

    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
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

private struct ThemeSecondaryForeground: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content.foregroundStyle(AppTheme.labelSecondary(scheme))
    }
}

private struct ThemeTertiaryForeground: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content.foregroundStyle(AppTheme.labelTertiary(scheme))
    }
}
