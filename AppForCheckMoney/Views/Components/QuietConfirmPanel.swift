import SwiftUI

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

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.spaceItem) {
            Text(title)
                .font(AppTheme.TypeScale.headline)
            if let message, !message.isEmpty {
                ExpandableText(text: message, collapsedLines: 4)
            }
            HStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    onCancel()
                } label: {
                    Text(L10n.string("common.cancel"))
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: AppTheme.touchMin)
                        .padding(.horizontal, 8)
                        .modifier(QuietConfirmButtonChrome(emphasized: false, destructive: false))
                }
                .quietPress()
                .accessibilityHint(L10n.string("a11y.confirm.cancelHint"))

                Button {
                    if confirmDestructive {
                        Haptics.warning()
                    } else {
                        Haptics.saved()
                    }
                    onConfirm()
                } label: {
                    Text(confirmTitle)
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                        .foregroundStyle(confirmDestructive ? AppTheme.expense : AppTheme.accent)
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
        .modifier(QuietConfirmPanelChrome(scheme: colorScheme, reduceTransparency: reduceTransparency))
        .padding(.horizontal, AppTheme.pageInset + 6)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .transition(reduceMotion ? .opacity : .scale(scale: 0.97).combined(with: .opacity))
        .animation(reduceMotion ? .easeOut(duration: 0.15) : AppTheme.springFluid, value: title)
    }
}

private struct QuietConfirmButtonChrome: ViewModifier {
    var emphasized: Bool
    var destructive: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = AppTheme.continuousRect(AppTheme.radiusControl)
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(
                emphasized ? .regular.interactive() : .regular,
                in: shape
            )
            .overlay {
                if emphasized {
                    shape.strokeBorder(
                        (destructive ? AppTheme.expense : AppTheme.accent).opacity(0.35),
                        lineWidth: AppTheme.borderWidth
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
                                ? (destructive ? AppTheme.expense : AppTheme.accent).opacity(0.32)
                                : AppTheme.hairline(scheme),
                            lineWidth: AppTheme.borderWidth
                        )
                    }
            }
        }
    }
}

private struct QuietConfirmPanelChrome: ViewModifier {
    var scheme: ColorScheme
    var reduceTransparency: Bool

    func body(content: Content) -> some View {
        let shape = AppTheme.continuousRect(AppTheme.radiusPanel)
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay {
                        shape.strokeBorder(AppTheme.hairline(scheme), lineWidth: AppTheme.borderWidth)
                    }
            }
        }
    }
}
