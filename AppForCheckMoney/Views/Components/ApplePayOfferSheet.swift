import SwiftUI

/// Soft first-launch offer: open the short Apple Pay / Wallet automation guide.
struct ApplePayOfferSheet: View {
    var onOpenGuide: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                L10n.text("applePay.offer.body")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                L10n.text("applePay.terminalOnlyNote")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppTheme.pageInset)
            .padding(.top, AppTheme.spaceGroup)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .navigationTitle(L10n.string("applePay.offer.title"))
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: AppTheme.spaceTight) {
                    Button {
                        ApplePayOfferStore.markOffered()
                        onOpenGuide()
                    } label: {
                        L10n.text("applePay.offer.setup")
                    }
                    .buttonStyle(BrandPrimaryButtonStyle())

                    Button {
                        ApplePayOfferStore.markOffered()
                        onDismiss()
                    } label: {
                        L10n.text("applePay.offer.later")
                    }
                    .buttonStyle(BrandPrimaryButtonStyle(secondary: true))
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.top, AppTheme.spaceTight)
                .padding(.bottom, AppTheme.spaceTight)
                .background(.bar)
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(false)
        // Mark offered only from Setup / Later buttons - accidental swipe should not
        // permanently suppress the first-run tip.
    }
}
