import SwiftUI

/// Horizontal currency chips that render BYN via `BynText` (U+E000 + CheckMoneyBYN).
///
/// Native `Picker` / `.segmented` / `Menu` drop custom fonts, so PUA becomes tofu there —
/// never put `displaySymbol` or `MoneyFormat.currency` into those controls.
struct CurrencyChipPicker: View {
    @Binding var selection: AppCurrency
    var currencies: [AppCurrency]?
    @ObservedObject private var enabledCurrencies = EnabledCurrencies.shared

    private var resolvedCurrencies: [AppCurrency] {
        currencies ?? enabledCurrencies.pickerCurrencies
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(resolvedCurrencies) { code in
                    Button {
                        selection = code
                    } label: {
                        HStack(spacing: 6) {
                            currencyChipSymbol(for: code)
                            // Monospaced ISO code + fixedSize so GBP never clips to "GBI".
                            Text(verbatim: code.code)
                                .font(.subheadline.weight(.semibold).monospaced())
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: true)
                        }
                        .dynamicTypeSize(...DynamicTypeSize.large)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .glassChip(selected: selection == code)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(code.menuSafeTitle)
                    .accessibilityAddTraits(selection == code ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder
    private func currencyChipSymbol(for code: AppCurrency) -> some View {
        // Fixed cap: BYN PUA glyph ignores Dynamic Type sensibly and can blow up the chip row.
        if code == .byn {
            BynText(
                code.displaySymbol,
                size: 15,
                weight: .semibold,
                design: .default
            )
        } else {
            BynText(
                code.displaySymbol,
                style: .subheadline,
                weight: .semibold,
                design: .default
            )
        }
    }
}
