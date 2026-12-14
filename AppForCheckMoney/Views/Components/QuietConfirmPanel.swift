import SwiftUI

/// Canonical name for the quiet glass confirm (Cancel + short destructive verb).
/// Aligns with the shared AppConfirmationDialog naming used across Settings.
typealias AppConfirmationDialog = QuietConfirmOverlay

/// Compact glass confirm — quiet HIG surface, no bulky system action sheet.
struct QuietConfirmPanel: View {
    let title: String
    var message: String? = nil
    let confirmTitle: String
    var confirmDestructive: Bool = true
    let onConfirm: () -> Void
    let onCancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.spaceItem) {
            Text(title)
                .font(AppTheme.TypeScale.headline)
                .foregroundStyle(AppTheme.quietConfirmTitle(colorScheme, increased: contrast == .increased))
            if let message, !message.isEmpty {
                ExpandableText(text: message, collapsedLines: 4)
                    .foregroundStyle(AppTheme.quietConfirmBody(colorScheme, increased: contrast == .increased))
            }
            HStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    onCancel()
                } label: {
                    L10n.text("common.cancel")
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: AppTheme.touchMin)
                        .padding(.horizontal, 8)
                        .modifier(QuietConfirmButtonChrome(emphasized: false, destructive: false))
                }
                .quietPress()
                .accessibilityHint(L10n.string("a11y.confirm.cancelHint"))

                Button {
                    // Do not haptic success before async onConfirm (leave/delete may fail) — V4-P1-QC.
                    // Callers fire Haptics.saved() / error after the real outcome.
                    onConfirm()
                } label: {
                    Text(confirmTitle)
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                        .foregroundStyle(confirmDestructive ? AppTheme.expense : AppTheme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: AppTheme.touchMin)
                        .padding(.horizontal, 8)
                        .modifier(
                            QuietConfirmButtonChrome(
                                emphasized: true,
                                destructive: confirmDestructive
                            )
                        )
                }
                .quietPress()
                .accessibilityHint(
                    confirmDestructive
                        ? L10n.string("a11y.confirm.destructiveHint")
                        : L10n.string("a11y.confirm.confirmHint")
                )
            }
        }
        .padding(20)
        .modifier(
            QuietConfirmPanelChrome(
                scheme: colorScheme,
                reduceTransparency: reduceTransparency,
                increasedContrast: contrast == .increased
            )
        )
        .padding(.horizontal, AppTheme.pageInset + 6)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .transition(reduceMotion ? .opacity : .scale(scale: 0.97).combined(with: .opacity))
        .animation(reduceMotion ? .easeOut(duration: 0.15) : AppTheme.springFluid, value: title)
    }
}

/// Dimmed backdrop + QuietConfirmPanel. Use for every destructive / reset confirm.
struct QuietConfirmOverlay: View {
    let title: String
    var message: String? = nil
    let confirmTitle: String
    var confirmDestructive: Bool = true
    /// When false, tapping the dimmer does nothing (e.g. irreversible data wipe).
    var dismissOnBackdropTap: Bool = true
    let onConfirm: () -> Void
    let onCancel: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    guard dismissOnBackdropTap else { return }
                    onCancel()
                }
                .accessibilityHidden(true)
            QuietConfirmPanel(
                title: title,
                message: message,
                confirmTitle: confirmTitle,
                confirmDestructive: confirmDestructive,
                onConfirm: onConfirm,
                onCancel: onCancel
            )
        }
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
        .zIndex(10)
    }
}

/// Choice confirm: primary destructive, secondary select, then Cancel — same quiet glass.
struct AppConfirmChoiceOverlay: View {
    let title: String
    var message: String? = nil
    let primaryTitle: String
    var primaryDestructive: Bool = true
    let secondaryTitle: String
    let onPrimary: () -> Void
    let onSecondary: () -> Void
    let onCancel: () -> Void
    var dismissOnBackdropTap: Bool = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    guard dismissOnBackdropTap else { return }
                    onCancel()
                }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: AppTheme.spaceItem) {
                Text(title)
                    .font(AppTheme.TypeScale.headline)
                    .foregroundStyle(AppTheme.quietConfirmTitle(colorScheme, increased: contrast == .increased))
                if let message, !message.isEmpty {
                    ExpandableText(text: message, collapsedLines: 4)
                        .foregroundStyle(AppTheme.quietConfirmBody(colorScheme, increased: contrast == .increased))
                }
                VStack(spacing: 10) {
                    choiceButton(
                        title: primaryTitle,
                        destructive: primaryDestructive,
                        emphasized: true
                    ) {
                        // V4-P1-QC: no success haptic before async work; callers haptic on outcome.
                        onPrimary()
                    }
                    choiceButton(
                        title: secondaryTitle,
                        destructive: false,
                        emphasized: false
                    ) {
                        Haptics.tap()
                        onSecondary()
                    }
                    choiceButton(
                        title: L10n.string("common.cancel"),
                        destructive: false,
                        emphasized: false
                    ) {
                        Haptics.tap()
                        onCancel()
                    }
                    .accessibilityHint(L10n.string("a11y.confirm.cancelHint"))
                }
            }
            .padding(20)
            .modifier(
                QuietConfirmPanelChrome(
                    scheme: colorScheme,
                    reduceTransparency: reduceTransparency,
                    increasedContrast: contrast == .increased
                )
            )
            .padding(.horizontal, AppTheme.pageInset + 6)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
        .zIndex(10)
    }

    private func choiceButton(
        title: String,
        destructive: Bool,
        emphasized: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                .foregroundStyle(destructive ? AppTheme.expense : AppTheme.quietConfirmTitle(colorScheme, increased: contrast == .increased))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .frame(minHeight: AppTheme.touchMin)
                .padding(.horizontal, 8)
                .modifier(QuietConfirmButtonChrome(emphasized: emphasized, destructive: destructive))
        }
        .quietPress()
    }
}

extension View {
    /// Presents `QuietConfirmOverlay` when `isPresented` is true.
    func appConfirm(
        isPresented: Binding<Bool>,
        title: String,
        message: String? = nil,
        confirmTitle: String,
        confirmDestructive: Bool = true,
        dismissOnBackdropTap: Bool = true,
        onConfirm: @escaping () -> Void
    ) -> some View {
        overlay {
            if isPresented.wrappedValue {
                QuietConfirmOverlay(
                    title: title,
                    message: message,
                    confirmTitle: confirmTitle,
                    confirmDestructive: confirmDestructive,
                    dismissOnBackdropTap: dismissOnBackdropTap,
                    onConfirm: {
                        isPresented.wrappedValue = false
                        onConfirm()
                    },
                    onCancel: { isPresented.wrappedValue = false }
                )
            }
        }
    }
}

struct QuietConfirmButtonChrome: ViewModifier {
    var emphasized: Bool
    var destructive: Bool
    /// Solid accent fill for primary Save (VoiceBatch). QuietConfirm uses glass only.
    var filled: Bool = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = AppTheme.continuousRect(AppTheme.radiusControl)
        let strokeOpacity: Double = contrast == .increased ? 0.55 : 0.35
        let border = AppTheme.quietBorderWidth(increased: contrast == .increased)
        if filled {
            // Primary money Save stays brand accent (HIG primary). Chrome Cancel uses metal.
            content
                .foregroundStyle(.white)
                .background {
                    shape.fill(destructive ? AppTheme.expense : AppTheme.accent)
                }
        } else if #available(iOS 26.0, *), !reduceTransparency {
            content
                .background {
                    shape.fill(
                        scheme == .light
                            ? AppTheme.chromeControlFill(scheme).opacity(0.92)
                            : Color.clear
                    )
                }
                .glassEffect(
                    emphasized ? .regular.interactive() : .regular,
                    in: shape
                )
                .overlay {
                    if emphasized {
                        shape.strokeBorder(
                            (destructive ? AppTheme.expense : AppTheme.accent).opacity(strokeOpacity),
                            lineWidth: border
                        )
                    } else if contrast == .increased {
                        shape.strokeBorder(AppTheme.hairline(scheme, increased: true), lineWidth: border)
                    }
                }
        } else if reduceTransparency || scheme == .light {
            content.background {
                shape
                    .fill(
                        emphasized
                            ? AppTheme.chromeControlFillPressed(scheme)
                            : AppTheme.chromeControlFill(scheme)
                    )
                    .overlay {
                        shape.strokeBorder(
                            emphasized
                                ? (destructive ? AppTheme.expense : AppTheme.accent).opacity(
                                    contrast == .increased ? 0.5 : 0.32
                                )
                                : AppTheme.hairline(scheme, increased: contrast == .increased),
                            lineWidth: border
                        )
                    }
            }
        } else {
            content.background {
                shape
                    .fill(emphasized ? AnyShapeStyle(.thinMaterial) : AnyShapeStyle(.ultraThinMaterial))
                    .overlay {
                        shape.strokeBorder(
                            emphasized
                                ? (destructive ? AppTheme.expense : AppTheme.accent).opacity(
                                    contrast == .increased ? 0.5 : 0.32
                                )
                                : AppTheme.hairline(scheme, increased: contrast == .increased),
                            lineWidth: border
                        )
                    }
            }
        }
    }
}

struct QuietConfirmPanelChrome: ViewModifier {
    var scheme: ColorScheme
    var reduceTransparency: Bool
    var increasedContrast: Bool

    func body(content: Content) -> some View {
        let shape = AppTheme.continuousRect(AppTheme.radiusPanel)
        let border = AppTheme.quietBorderWidth(increased: increasedContrast)
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular, in: shape)
                .overlay {
                    if increasedContrast {
                        shape.strokeBorder(AppTheme.hairline(scheme, increased: true), lineWidth: border)
                    }
                }
        } else if reduceTransparency {
            content.background {
                shape
                    .fill(AppTheme.cardOpaque(scheme))
                    .overlay {
                        shape.strokeBorder(
                            AppTheme.hairline(scheme, increased: increasedContrast),
                            lineWidth: border
                        )
                    }
            }
        } else {
            content.background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay {
                        shape.strokeBorder(
                            AppTheme.hairline(scheme, increased: increasedContrast),
                            lineWidth: border
                        )
                    }
            }
        }
    }
}
