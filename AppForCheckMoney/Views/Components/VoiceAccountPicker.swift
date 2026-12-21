import SwiftUI

/// Account chip for voice confirm: Personal/Shared one-tap (when share is active),
/// then wallet rows. Remembers the last choice for the next utterance.
struct VoiceAccountPicker: View {
    let personalAccounts: [MoneyAccount]
    var sharedActive: Bool = false
    var sharedAccounts: [SharedBudgetAccount] = []
    @Binding var selectedId: String
    var label: String = L10n.string("field.account")
    /// When true, only shared options (Spaces mic — no personal choice).
    var sharedOnly: Bool = false
    /// Destination picker on a transfer confirm must not overwrite the last voice wallet.
    var remembersSelection: Bool = true

    private struct Option: Identifiable {
        let id: String
        let title: String
    }

    private var prefersSharedBinding: Binding<Bool> {
        Binding(
            get: { VoiceLedgerDestination.isSharedSelection(selectedId) },
            set: { useShared in
                if useShared {
                    selectedId = VoiceLedgerDestination.resolvedSharedSelectionId(
                        sharedAccounts: sharedAccounts
                    )
                } else {
                    if let remembered = VoiceLedgerDestination.rememberedSelectionId,
                       !VoiceLedgerDestination.isSharedSelection(remembered),
                       personalAccounts.contains(where: { $0.id == remembered && !$0.isArchived }) {
                        selectedId = remembered
                    } else {
                        selectedId = AccountCatalog.primaryId(in: personalAccounts)
                    }
                }
                VoiceLedgerDestination.remember(selectionId: selectedId)
            }
        )
    }

    /// Shared chrome stays in the tree and appears only when the release flag is on.
    private var offerShared: Bool {
        ProductFeatures.sharedBudgetEnabled && sharedActive
    }

    private var lockToShared: Bool {
        ProductFeatures.sharedBudgetEnabled && sharedOnly
    }

    private var options: [Option] {
        var rows: [Option] = []
        let useShared = lockToShared || (offerShared && VoiceLedgerDestination.isSharedSelection(selectedId))
        if useShared {
            rows.append(
                Option(id: VoiceLedgerDestination.sharedRootToken, title: L10n.string("voice.ledger.shared"))
            )
            for account in sharedAccounts.sorted(by: {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }) {
                rows.append(
                    Option(
                        id: VoiceLedgerDestination.sharedAccountToken(account.id),
                        title: account.name
                    )
                )
            }
        } else {
            for account in AccountCatalog.active(personalAccounts) {
                var title = "\(account.name) · \(account.currency.code)"
                if account.isPrimary {
                    title += " · \(L10n.string("accounts.primaryBadge"))"
                }
                rows.append(Option(id: account.id, title: title))
            }
        }
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if offerShared, !lockToShared {
                Picker(selection: prefersSharedBinding) {
                    L10n.text("voice.ledger.personal").tag(false)
                    L10n.text("voice.ledger.shared").tag(true)
                } label: {
                    L10n.text("voice.ledger.destination")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("voice.ledger.destination")
                .accessibilityLabel(L10n.string("voice.ledger.destination"))
            }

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
            guard remembersSelection else { return }
            VoiceLedgerDestination.remember(selectionId: newValue)
        }
    }

    private func ensureSelection() {
        if options.contains(where: { $0.id == selectedId }) { return }
        if lockToShared, offerShared {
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
