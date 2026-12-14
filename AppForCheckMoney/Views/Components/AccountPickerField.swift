import SwiftUI

/// Quiet segmented / menu picker for booking onto an account.
struct AccountPickerField: View {
    let accounts: [MoneyAccount]
    @Binding var selectedId: String
    var label: String = L10n.string("field.account")

    private var options: [MoneyAccount] {
        AccountCatalog.active(accounts)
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
                    ForEach(options, id: \.persistentModelID) { account in
                        Text(verbatim: chipTitle(account)).tag(account.id)
                    }
                } label: {
                    Text(verbatim: label)
                }
                .pickerStyle(.segmented)
            } else {
                Picker(selection: $selectedId) {
                    ForEach(options, id: \.persistentModelID) { account in
                        Label {
                            Text(verbatim: "\(account.name) · \(account.currency.code)")
                        } icon: {
                            Image(systemName: account.symbolName)
                        }
                        .tag(account.id)
                    }
                } label: {
                    Text(verbatim: label)
                }
                .pickerStyle(.menu)
            }
        }
        .onAppear { ensureSelection() }
        .onChange(of: accounts.map(\.id)) { _, _ in ensureSelection() }
    }

    private func chipTitle(_ account: MoneyAccount) -> String {
        let base = "\(account.name) · \(account.currency.code)"
        if account.isPrimary {
            return "\(base) · \(L10n.string("accounts.primaryBadge"))"
        }
        return base
    }

    private func ensureSelection() {
        if options.contains(where: { $0.id == selectedId }) { return }
        selectedId = AccountCatalog.primaryId(in: accounts)
    }
}
