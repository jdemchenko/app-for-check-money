import SwiftUI

/// Account / guest prep screen — Sign in with Apple stub + iCloud sync prefs (UserDefaults only).
struct AccountView: View {
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var settings: AppSettingsStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.spaceSection) {
                    signInBlock
                    syncBlock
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
        .preferredColorScheme(settings.appearance.preferredColorScheme)
    }

    private var signInBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("account.signIn.section"))
            Text(L10n.string("account.signIn.hint"))
                .font(.footnote)
                .themeTertiary()

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                VStack(alignment: .leading, spacing: 12) {
                    // Visual stub — no AuthenticationServices / entitlement.
                    Button(action: {}) {
                        HStack(spacing: 8) {
                            Image(systemName: "apple.logo")
                                .font(.body.weight(.medium))
                            Text(L10n.string("account.signIn.apple"))
                                .font(.body.weight(.semibold))
                        }
                        .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white : Color.black)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(true)
                    .opacity(0.55)
                    .accessibilityLabel(L10n.string("account.signIn.apple"))
                    .accessibilityHint(L10n.string("account.signIn.comingSoon"))

                    Text(L10n.string("account.signIn.comingSoon"))
                        .font(.caption)
                        .themeTertiary()
                }
            }
        }
    }

    private var syncBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("account.sync.section"))
            Text(L10n.string("account.sync.hint"))
                .font(.footnote)
                .themeTertiary()

            GlassPanel(padding: 8, corner: AppTheme.cornerMedium) {
                VStack(alignment: .leading, spacing: 0) {
                    Toggle(L10n.string("account.sync.toggle"), isOn: $account.iCloudSyncEnabled)
                        .tint(AppTheme.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)

                    Divider().opacity(0.2).padding(.leading, 12)

                    SettingsMenuRow(
                        title: L10n.string("account.sync.frequency"),
                        selectionTitle: L10n.string(account.syncFrequency.titleKey),
                        isEnabled: account.iCloudSyncEnabled,
                        selection: $account.syncFrequency,
                        options: SyncFrequency.allCases,
                        optionTitle: { L10n.string($0.titleKey) }
                    )

                    if account.showsSyncWipeWarning {
                        syncWipeWarning
                            .padding(.horizontal, 12)
                            .padding(.bottom, 12)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .animation(AppTheme.springFluid, value: account.showsSyncWipeWarning)
            }
        }
    }

    private var syncWipeWarning: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.expense)
                .font(.body)
                .accessibilityHidden(true)
            Text(L10n.string("account.sync.wipeWarning"))
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            AppTheme.continuousRect(AppTheme.radiusControl)
                .fill(AppTheme.expense.opacity(colorScheme == .dark ? 0.18 : 0.12))
                .overlay {
                    AppTheme.continuousRect(AppTheme.radiusControl)
                        .strokeBorder(AppTheme.expense.opacity(0.35), lineWidth: AppTheme.borderWidth)
                }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    AccountView()
        .environmentObject(AppSettingsStore.shared)
}
