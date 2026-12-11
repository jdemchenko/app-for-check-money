import SwiftUI

/// Quiet collapsible settings block with remembered expand state.
struct SettingsDisclosureSection<Leading: View, Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isExpanded: Bool
    var collapsedSummary: String? = nil
    /// When true, collapsed summary may contain U+E000 — render with `BynText`.
    var collapsedSummaryUsesBynGlyph: Bool = false
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        title: String,
        subtitle: String? = nil,
        isExpanded: Binding<Bool>,
        collapsedSummary: String? = nil,
        collapsedSummaryUsesBynGlyph: Bool = false,
        @ViewBuilder leading: @escaping () -> Leading = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self._isExpanded = isExpanded
        self.collapsedSummary = collapsedSummary
        self.collapsedSummaryUsesBynGlyph = collapsedSummaryUsesBynGlyph
        self.leading = leading
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                var transaction = Transaction(animation: reduceMotion ? nil : AppTheme.springFluid)
                transaction.disablesAnimations = reduceMotion
                withTransaction(transaction) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    leading()
                    VStack(alignment: .leading, spacing: 2) {
                        QuietSectionLabel(text: title)
                        if let subtitle, isExpanded {
                            Text(subtitle)
                                .font(.footnote)
                                .themeTertiary()
                                .fixedSize(horizontal: false, vertical: true)
                        } else if !isExpanded, let collapsedSummary, !collapsedSummary.isEmpty {
                            Group {
                                if collapsedSummaryUsesBynGlyph
                                    || collapsedSummary.contains(BynCurrencySymbol.character)
                                {
                                    BynText(collapsedSummary, style: .footnote)
                                } else {
                                    Text(collapsedSummary)
                                        .font(.footnote)
                                }
                            }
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
                    .transition(.opacity)
            }
        }
    }
}
