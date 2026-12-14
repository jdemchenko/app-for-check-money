import SwiftUI

/// Account chip for voice confirm: personal wallets + optional «Общий» / CMSharedAccount rows.
struct VoiceAccountPicker: View {
    let personalAccounts: [MoneyAccount]
    var sharedActive: Bool = false
    var sharedAccounts: [SharedBudgetAccount] = []
    @Binding var selectedId: String
    var label: String = L10n.string("field.account")
    /// When true, only shared options (Spaces mic — no personal choice).
    var sharedOnly: Bool = false

    private struct Option: Identifiable {
        let id: String
        let title: String
    }

    private var options: [Option] {
        var rows: [Option] = []
        if !sharedOnly {
            for account in AccountCatalog.active(personalAccounts) {
                var title = "\(account.name) · \(account.currency.code)"
                if account.isPrimary {
                    title += " · \(L10n.string("accounts.primaryBadge"))"
                }
                rows.append(Option(id: account.id, title: title))
            }
        }
        if sharedActive {
            rows.append(Option(id: VoiceLedgerDestination.sharedRootToken, title: L10n.string("voice.ledger.shared")))
            for account in sharedAccounts.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
                rows.append(
                    Option(
                        id: VoiceLedgerDestination.sharedAccountToken(account.id),
                        title: account.name
                    )
                )
            }
        }
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if options.isEmpty {
                L10n.text("accounts.empty")
                    .font(.subheadline)
                    .themeTertiary()
            } else if options.count <= 3 {
                Picker(selection: $selectedId) {
                    ForEach(options) { option in
                        Text(verbatim: option.title).tag(option.id)
                    }
                } label: {
                    Text(verbatim: label)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("voice.account.picker")
            } else {
                Picker(selection: $selectedId) {
                    ForEach(options) { option in
                        Text(verbatim: option.title).tag(option.id)
                    }
                } label: {
                    Text(verbatim: label)
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("voice.account.picker")
            }
        }
        .onAppear { ensureSelection() }
        .onChange(of: options.map(\.id)) { _, _ in ensureSelection() }
        .onChange(of: selectedId) { _, newValue in
            VoiceLedgerDestination.remember(selectionId: newValue)
        }
    }

    private func ensureSelection() {
        if options.contains(where: { $0.id == selectedId }) { return }
        if sharedOnly, sharedActive {
            selectedId = VoiceLedgerDestination.resolvedSharedSelectionId(sharedAccounts: sharedAccounts)
            return
        }
        selectedId = VoiceLedgerDestination.seedSelectionId(
            sharedActive: sharedActive,
            sharedAccounts: sharedAccounts,
            personalAccounts: personalAccounts,
            spokenAccountId: nil
        )
    }
}
