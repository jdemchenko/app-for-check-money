import SwiftUI

/// Quiet collapsible settings block with remembered expand state.
struct SettingsDisclosureSection<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isExpanded: Bool
    /// Optional leading accessory in the header (e.g. profile avatar).
    var leading: AnyView? = nil
    /// Optional trailing summary when collapsed.
    var collapsedSummary: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(AppTheme.springFluid) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    if let leading {
                        leading
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        QuietSectionLabel(text: title)
                        if let subtitle, isExpanded {
                            Text(subtitle)
                                .font(.footnote)
                                .themeTertiary()
                                .fixedSize(horizontal: false, vertical: true)
                        } else if !isExpanded, let collapsedSummary, !collapsedSummary.isEmpty {
                            Text(collapsedSummary)
                                .font(.footnote)
                                .themeTertiary()
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .themeTertiary()
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(
                isExpanded
                    ? L10n.string("settings.section.expanded")
                    : L10n.string("settings.section.collapsed")
            )
            .accessibilityHint(L10n.string("settings.section.toggleHint"))

            if isExpanded {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(AppTheme.springFluid, value: isExpanded)
    }
}
