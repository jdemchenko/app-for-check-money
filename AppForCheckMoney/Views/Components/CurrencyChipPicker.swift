import SwiftUI

/// Horizontal currency chips that render BYN via `BynText` (U+E000 + CheckMoneyBYN).
///
/// Native `Picker` / `.segmented` / `Menu` drop custom fonts, so PUA becomes tofu there —
/// never put `displaySymbol` or `MoneyFormat.currency` into those controls.
struct CurrencyChipPicker: View {
    @Binding var selection: AppCurrency
    var currencies: [AppCurrency] = AppCurrency.allCases

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(currencies) { code in
                    Button {
                        selection = code
                    } label: {
                        HStack(spacing: 6) {
                            BynText(
                                code.displaySymbol,
                                style: .subheadline,
                                weight: .semibold,
                                design: .default
                            )
                            // Monospaced ISO code + fixedSize so GBP never clips to "GBI".
                            Text(verbatim: code.code)
                                .font(.subheadline.weight(.semibold).monospaced())
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: true)
                        }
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
}
