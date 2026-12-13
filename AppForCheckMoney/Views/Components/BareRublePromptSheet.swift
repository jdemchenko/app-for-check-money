import SwiftUI

/// First-run / Settings: how voice should map bare «руб» / «р».
/// Native sheet + insetGrouped Form (HIG), not a custom glass card.
struct BareRublePromptSheet: View {
    var onDone: () -> Void = {}

    @ObservedObject private var currencySettings = CurrencySettings.shared
    @State private var selection: AppCurrency

    init(onDone: @escaping () -> Void = {}) {
        self.onDone = onDone
        let primary = CurrencySettings.shared.displayCurrency
        _selection = State(initialValue: primary == .rub ? .rub : .byn)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    L10n.text("settings.bareRubleHint")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }

                Section {
                    bareRow(.byn, title: L10n.string("settings.bareRubleByn"))
                    bareRow(.rub, title: L10n.string("settings.bareRubleRub"))
                }
            }
            .metalListScreen()
            .navigationTitle(L10n.string("settings.bareRubleTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.done")) {
                        currencySettings.completeBareRublePrompt(selection: selection)
                        onDone()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func bareRow(_ code: AppCurrency, title: String) -> some View {
        Button {
            selection = code
        } label: {
            HStack(spacing: 12) {
                BynText(code.displaySymbol, style: .body, weight: .semibold, design: .monospaced)
                    .frame(width: 36, alignment: .leading)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                if selection == code {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == code ? [.isSelected] : [])
    }
}

/// Settings destination: change bare «руб» / «р» mapping after first-run.
struct BareRubleSettingsForm: View {
    @ObservedObject private var currencySettings = CurrencySettings.shared

    var body: some View {
        Form {
            Section {
                bareRow(.byn, title: L10n.string("settings.bareRubleByn"))
                bareRow(.rub, title: L10n.string("settings.bareRubleRub"))
            } footer: {
                L10n.text("settings.bareRubleHint")
            }
        }
        .metalListScreen()
        .navigationTitle(L10n.string("settings.bareRubleTitle"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bareRow(_ code: AppCurrency, title: String) -> some View {
        Button {
            currencySettings.bareRubleCurrency = code == .rub ? .rub : .byn
            SharedBareRubleCurrency.promptDone = true
        } label: {
            HStack(spacing: 12) {
                BynText(code.displaySymbol, style: .body, weight: .semibold, design: .monospaced)
                    .frame(width: 36, alignment: .leading)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                if currencySettings.bareRubleCurrency == code {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(
            currencySettings.bareRubleCurrency == code ? [.isSelected] : []
        )
    }
}
