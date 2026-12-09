import SwiftUI

/// Soft first-launch offer to set up Apple Pay auto-log. Dismissible; guide stays in Settings/Home.
struct ApplePayOfferSheet: View {
    var onOpenGuide: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                Text(L10n.string("applePay.offer.body"))
                    .font(.body)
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
                        Text(L10n.string("applePay.offer.setup"))
                    }
                    .buttonStyle(BrandPrimaryButtonStyle())

                    Button {
                        ApplePayOfferStore.markOffered()
                        onDismiss()
                    } label: {
                        Text(L10n.string("applePay.offer.later"))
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
        .onDisappear {
            ApplePayOfferStore.markOffered()
        }
    }
}
