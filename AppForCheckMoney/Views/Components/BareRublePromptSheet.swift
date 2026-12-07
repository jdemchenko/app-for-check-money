import SwiftUI

/// Quiet first-run sheet: how voice should map bare «руб» / «р».
struct BareRublePromptSheet: View {
    var onDone: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var currencySettings = CurrencySettings.shared

    @State private var selection: AppCurrency

    init(onDone: @escaping () -> Void = {}) {
        self.onDone = onDone
        let primary = CurrencySettings.shared.displayCurrency
        _selection = State(initialValue: primary == .rub ? .rub : .byn)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.spaceSection) {
            VStack(alignment: .leading, spacing: AppTheme.spaceTight) {
                Text(L10n.string("settings.bareRubleTitle"))
                    .font(AppTheme.TypeScale.title3.weight(.semibold))
                Text(L10n.string("settings.bareRubleHint"))
                    .font(AppTheme.TypeScale.footnote)
                    .themeSecondary()
            }

            GlassPanel(padding: 8, corner: AppTheme.cornerMedium) {
                VStack(spacing: 0) {
                    bareOption(.byn)
                    Divider().opacity(0.2).padding(.leading, 48)
                    bareOption(.rub)
                }
            }

            GlassActionButton(title: L10n.string("common.done")) {
                currencySettings.completeBareRublePrompt(selection: selection)
                onDone()
            }
        }
        .padding(24)
        .frame(maxWidth: 420)
        .background {
            AppTheme.continuousRect(AppTheme.radiusPanel)
                .fill(.ultraThinMaterial)
                .overlay {
                    AppTheme.continuousRect(AppTheme.radiusPanel)
                        .strokeBorder(AppTheme.hairline(colorScheme), lineWidth: AppTheme.borderWidth)
                }
        }
        .padding(AppTheme.pageInset)
    }

    private func bareOption(_ code: AppCurrency) -> some View {
        Button {
            selection = code
        } label: {
            HStack(spacing: 12) {
                Text(code.displaySymbol)
                    .font(BynCurrencySymbol.font(.body, weight: .semibold, design: .monospaced))
                    .frame(width: 36, alignment: .leading)
                    .foregroundStyle(.secondary)
                Text(code == .rub
                     ? L10n.string("settings.bareRubleRub")
                     : L10n.string("settings.bareRubleByn"))
                    .font(.body)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                if selection == code {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
