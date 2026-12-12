import SwiftUI

/// Quiet Settings/Account row with a trailing Menu (dropdown), matching disclosure chrome.
struct SettingsMenuRow<Selection: Hashable, Content: View>: View {
    let title: String
    let selectionTitle: String
    /// When true, `selectionTitle` may contain U+E000 and is drawn with `BynText`.
    var selectionUsesBynGlyph: Bool = false
    var isEnabled: Bool = true
    @Binding var selection: Selection
    let options: [Selection]
    let optionTitle: (Selection) -> String
    @ViewBuilder var optionLabel: (Selection) -> Content

    init(
        title: String,
        selectionTitle: String,
        selectionUsesBynGlyph: Bool = false,
        isEnabled: Bool = true,
        selection: Binding<Selection>,
        options: [Selection],
        optionTitle: @escaping (Selection) -> String,
        @ViewBuilder optionLabel: @escaping (Selection) -> Content
    ) {
        self.title = title
        self.selectionTitle = selectionTitle
        self.selectionUsesBynGlyph = selectionUsesBynGlyph
        self.isEnabled = isEnabled
        self._selection = selection
        self.options = options
        self.optionTitle = optionTitle
        self.optionLabel = optionLabel
    }

    init(
        title: String,
        selectionTitle: String,
        selectionUsesBynGlyph: Bool = false,
        isEnabled: Bool = true,
        selection: Binding<Selection>,
        options: [Selection],
        optionTitle: @escaping (Selection) -> String
    ) where Content == Text {
        self.init(
            title: title,
            selectionTitle: selectionTitle,
            selectionUsesBynGlyph: selectionUsesBynGlyph,
            isEnabled: isEnabled,
            selection: selection,
            options: options,
            optionTitle: optionTitle,
            optionLabel: { Text(verbatim: optionTitle($0)) }
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: title)
                .font(.body)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Menu {
                Picker(selection: $selection) {
                    ForEach(options, id: \.self) { option in
                        // Native Menu/Picker labels cannot keep CheckMoneyBYN runs — ASCII only.
                        // Verbatim: do not re-localize against the device locale.
                        optionLabel(option).tag(option)
                    }
                } label: {
                    Text(verbatim: title)
                }
            } label: {
                HStack(spacing: 6) {
                    if selectionUsesBynGlyph {
                        BynText(selectionTitle, style: .subheadline)
                            .lineLimit(1)
                    } else {
                        Text(verbatim: selectionTitle)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .themeTertiary()
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background {
                    AppTheme.continuousRect(AppTheme.radiusControl)
                        .fill(Color.primary.opacity(0.06))
                }
            }
            .disabled(!isEnabled)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .opacity(isEnabled ? 1 : 0.55)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(selectionTitle.replacingOccurrences(
            of: BynCurrencySymbol.character,
            with: BynCurrencySymbol.plainText
        ))
    }
}
