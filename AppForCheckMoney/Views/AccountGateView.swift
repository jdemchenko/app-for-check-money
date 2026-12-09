import SwiftUI
import AuthenticationServices

/// One-shot first-launch gate: Sign in with Apple or continue without signing in.
/// Shown after onboarding; Home banner / Settings entry remain available later.
struct AccountGateView: View {
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var settings: AppSettingsStore

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.string("account.gate.title"))
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(L10n.string("account.gate.body"))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, AppTheme.pageInset)

                Spacer(minLength: 32)

                VStack(spacing: 12) {
                    SignInWithAppleButton(.signIn) { request in
                        request.requestedScopes = [.fullName, .email]
                    } onCompletion: { result in
                        account.handleAuthorizationResult(result)
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(maxWidth: .infinity)
                    .frame(height: AppTheme.buttonHeightPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusControl, style: .continuous))
                    .accessibilityLabel(L10n.string("account.signIn.apple"))

                    if account.isApplyingSignIn {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(L10n.string("account.signIn.working"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let message = account.signInErrorMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(AppTheme.expense)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        account.continueAsGuestFromGate()
                    } label: {
                        Text(L10n.string("account.gate.continueGuest"))
                            .frame(maxWidth: .infinity)
                            .frame(height: AppTheme.buttonHeightPrimary)
                    }
                    .buttonStyle(.bordered)
                    .tint(AppTheme.accent.opacity(0.85))
                    .disabled(account.isApplyingSignIn)

                    Text(L10n.string("account.gate.guestHint"))
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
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
