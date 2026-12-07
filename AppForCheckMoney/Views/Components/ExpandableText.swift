import SwiftUI

/// Quiet multi-line text that starts compact and expands on tap to show the full string.
/// Used for in-app feedback and notification-like copy (including future limit notices).
struct ExpandableText: View {
    let text: String
    var collapsedLines: Int = 2
    /// Defaults to BYN-capable cascade — quiet feedback / limit copy often embeds amounts.
    var font: Font = BynCurrencySymbol.font(.footnote)

    @State private var expanded = false

    var body: some View {
        Button {
            withAnimation(AppTheme.springFluid) {
                expanded.toggle()
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(text)
                    .font(font)
                    .themeSecondary()
                    .multilineTextAlignment(.leading)
                    .lineLimit(expanded ? nil : collapsedLines)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .themeTertiary()
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
        .accessibilityHint(
            expanded
                ? L10n.string("notification.collapseHint")
                : L10n.string("notification.expandHint")
        )
        .accessibilityAddTraits(.isButton)
    }
}
