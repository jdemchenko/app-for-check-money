import SwiftUI

/// Quiet glass strip for guest mode — opens Account when tapped.
struct GuestModeBanner: View {
    var onTap: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "person.crop.circle.badge.clock")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 28, alignment: .center)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("account.guest.bannerTitle"))
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(L10n.string("account.guest.bannerBody"))
                        .font(AppTheme.TypeScale.footnote)
                        .themeSecondary()
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
            .padding(.horizontal, AppTheme.spaceItem)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: AppTheme.touchMin, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .quietPress(scale: 0.99)
        .background { bannerChrome }
        .accessibilityElement(children: .combine)
        .accessibilityHint(L10n.string("account.guest.bannerHint"))
    }

    @ViewBuilder
    private var bannerChrome: some View {
        let shape = AppTheme.continuousRect(AppTheme.radiusGroup)
        if #available(iOS 26.0, *), !reduceTransparency {
            Color.clear
                .glassEffect(.regular, in: shape)
        } else {
            shape
                .fill(.ultraThinMaterial)
                .overlay {
                    shape.strokeBorder(AppTheme.hairline(colorScheme), lineWidth: AppTheme.borderWidth)
                }
        }
    }
}
