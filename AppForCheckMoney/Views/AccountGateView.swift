import SwiftUI
import AuthenticationServices

/// One-shot first-launch gate: Sign in with Apple or continue as guest.
/// Shown after onboarding; Home guest banner / Settings entry remain available later.
struct AccountGateView: View {
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var settings: AppSettingsStore

    var body: some View {
        ZStack {
            AtmosphereBackground()
            Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                VStack(alignment: .leading, spacing: 12) {
                    Text(L10n.string("account.gate.title"))
                        .font(AppTheme.TypeScale.title.weight(.semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(L10n.string("account.gate.body"))
                        .font(AppTheme.TypeScale.body)
                        .themeSecondary()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, AppTheme.pageInset)

                Spacer(minLength: 24)

                GlassPanel(padding: AppTheme.spaceItem, corner: AppTheme.cornerMedium) {
                    VStack(spacing: 12) {
                        SignInWithAppleButton(.signIn) { request in
                            request.requestedScopes = [.fullName, .email]
                        } onCompletion: { result in
                            account.handleAuthorizationResult(result)
                        }
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(maxWidth: .infinity)
                        .frame(height: max(48, AppTheme.touchMin))
                        .accessibilityLabel(L10n.string("account.signIn.apple"))

                        if let message = account.signInErrorMessage {
                            Text(message)
                                .font(AppTheme.TypeScale.caption)
                                .foregroundStyle(AppTheme.expense)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        GlassActionButton(title: L10n.string("account.gate.continueGuest")) {
                            account.continueAsGuestFromGate()
                        }

                        Text(L10n.string("account.gate.guestHint"))
                            .font(AppTheme.TypeScale.caption)
                            .themeTertiary()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, AppTheme.pageInset)
                .safeAreaPadding(.bottom, AppTheme.spaceGroup)
            }
        }
        .checkMoneyAppearance(settings)
        .accessibilityElement(children: .contain)
    }
}

#Preview {
    AccountGateView()
        .environmentObject(AppSettingsStore.shared)
}
