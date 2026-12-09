import SwiftUI
import AuthenticationServices
import UIKit

/// Account screen — optional Sign in with Apple + live iCloud sync status.
struct AccountView: View {
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var syncMonitor = CloudKitSyncMonitor.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var settings: AppSettingsStore
    @State private var confirmDeleteAccount = false

    var body: some View {
        NavigationStack {
            Form {
                iCloudSyncSection

                if account.state == .signedIn {
                    Section {
                        if let name = account.appleFullNameDisplay {
                            Text(name)
                                .font(.title3.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel(name)
                        }
                        if !account.appleEmail.isEmpty {
                            LabeledContent(L10n.string("account.signedIn.email")) {
                                Text(account.appleEmail)
                            }
                        } else if account.appleFullNameDisplay == nil {
                            Text(L10n.string("account.signedIn.emailPrivate"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Button(L10n.string("account.signOut"), role: .destructive) {
                            account.signOut()
                        }
                        .accessibilityHint(L10n.string("account.signOut.hint"))

                        Button(L10n.string("account.delete"), role: .destructive) {
                            confirmDeleteAccount = true
                        }
                        .accessibilityHint(L10n.string("account.delete.hint"))
                    } header: {
                        Text(L10n.string("account.signedIn.section"))
                    } footer: {
                        // Apple section must not claim CloudKit sync state - that lives in iCloudSyncSection.
                        Text(L10n.string("account.signedIn.hint") + "\n" + L10n.string("account.delete.footer"))
                    }
                } else {
                    Section {
                        SignInWithAppleButton(.signIn) { request in
                            request.requestedScopes = [.fullName, .email]
                        } onCompletion: { result in
                            account.handleAuthorizationResult(result)
                        }
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(maxWidth: .infinity)
                        .frame(height: AppTheme.buttonHeightPrimary)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .accessibilityLabel(L10n.string("account.signIn.apple"))

                        if account.isApplyingSignIn {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text(L10n.string("account.signIn.working"))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let message = account.signInErrorMessage {
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(AppTheme.expense)
                        }
                    } header: {
                        Text(L10n.string("account.signIn.section"))
                    } footer: {
                        Text(L10n.string("profile.localOnlyHint") + "\n" + L10n.string("account.signIn.hint"))
                    }
                }
            }
            .navigationTitle(L10n.string("account.title"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .confirmationDialog(
                L10n.string("account.delete.confirmTitle"),
                isPresented: $confirmDeleteAccount,
                titleVisibility: .visible
            ) {
                Button(L10n.string("account.delete.confirm"), role: .destructive) {
                    account.deleteAppleAccountLink()
                }
                Button(L10n.string("common.cancel"), role: .cancel) {}
            } message: {
                Text(L10n.string("account.delete.confirmBody"))
            }
            .onAppear {
                syncMonitor.retry()
            }
        }
        .checkMoneyAppearance(settings)
    }

    private var iCloudSyncSection: some View {
        Section {
            LabeledContent(L10n.string("icloud.mode.label")) {
                Text(syncMonitor.modeTitle)
                    .foregroundStyle(.secondary)
            }
            if !syncMonitor.lastSyncLine.isEmpty {
                Text(syncMonitor.lastSyncLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let reason = syncMonitor.unavailableReason {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let macHint = syncMonitor.macSyncHint {
                Text(macHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if syncMonitor.isImportingOrExporting || syncMonitor.waitingForCloudData {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(L10n.string("icloud.status.syncing"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if syncMonitor.needsICloudSignIn {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(L10n.string("icloud.openSystemSettings"), destination: url)
                }
            }
            Button(L10n.string("icloud.retry")) {
                syncMonitor.retry()
            }
        } header: {
            Text(L10n.string("icloud.title"))
        } footer: {
            Text(L10n.string("icloud.footer") + "\n" + L10n.string("account.sync.localOnlyNotice"))
        }
    }
}
