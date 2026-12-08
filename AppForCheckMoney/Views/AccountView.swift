import SwiftUI
import AuthenticationServices

/// Account screen — Sign in with Apple (local) + future iCloud sync prefs.
struct AccountView: View {
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var settings: AppSettingsStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.spaceSection) {
                    if account.state == .signedIn {
                        signedInBlock
                    } else {
                        signInBlock
                    }
                    // iCloud sync prefs stay in AccountStore for a future paid-team build,
                    // but the experimental toggles are hidden from App Store users.
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.vertical, AppTheme.spaceGroup)
            }
            .liquidScreen()
            .navigationTitle(L10n.string("account.title"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
        }
        .checkMoneyAppearance(settings)
    }

    private var signInBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("account.signIn.section"))
            Text(L10n.string("profile.localOnlyHint"))
                .font(.footnote)
                .themeTertiary()
                .fixedSize(horizontal: false, vertical: true)
            Text(L10n.string("account.signIn.hint"))
                .font(.footnote)
                .themeTertiary()
                .fixedSize(horizontal: false, vertical: true)

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                VStack(alignment: .leading, spacing: 12) {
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
                            .font(.caption)
                            .foregroundStyle(AppTheme.expense)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(message)
                    }
                }
            }
        }
    }

    private var signedInBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("account.signedIn.section"))
            Text(L10n.string("account.signedIn.hint"))
                .font(.footnote)
                .themeTertiary()

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                VStack(alignment: .leading, spacing: 12) {
                    labeledRow(
                        title: L10n.string("account.signedIn.name"),
                        value: account.resolvedAppleDisplayName
                    )
                    if !account.appleEmail.isEmpty {
                        labeledRow(
                            title: L10n.string("account.signedIn.email"),
                            value: account.appleEmail
                        )
                    } else if account.appleFullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(L10n.string("account.signedIn.emailPrivate"))
                            .font(.footnote)
                            .themeTertiary()
                    }

                    Button(role: .destructive) {
                        account.signOut()
                    } label: {
                        Text(L10n.string("account.signOut"))
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: AppTheme.touchMin)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.string("account.signOut"))
                    .accessibilityHint(L10n.string("account.signOut.hint"))
                }
            }
        }
    }

    private func labeledRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .themeTertiary()
            Text(value)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    AccountView()
        .environmentObject(AppSettingsStore.shared)
}
