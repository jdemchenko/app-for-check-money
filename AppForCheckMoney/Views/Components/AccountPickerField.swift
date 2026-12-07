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
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if options.isEmpty {
                Text(L10n.string("accounts.empty"))
                    .font(.subheadline)
                    .themeTertiary()
            } else if options.count <= 3 {
                Picker(label, selection: $selectedId) {
                    ForEach(options, id: \.id) { account in
                        Text(chipTitle(account)).tag(account.id)
                    }
                }
                .pickerStyle(.segmented)
            } else {
                Picker(label, selection: $selectedId) {
                    ForEach(options, id: \.id) { account in
                        Label {
                            Text("\(account.name) · \(account.currency.code)")
                        } icon: {
                            Image(systemName: account.symbolName)
                        }
                        .tag(account.id)
                    }
                }
                .pickerStyle(.menu)
            }
        }
        .onAppear { ensureSelection() }
        .onChange(of: accounts.map(\.id)) { _, _ in ensureSelection() }
    }

    private func chipTitle(_ account: MoneyAccount) -> String {
        if account.isPrimary {
            return "\(account.name) · \(account.currency.code)"
        }
        return "\(account.name) · \(account.currency.code)"
    }

    private func ensureSelection() {
        if options.contains(where: { $0.id == selectedId }) { return }
        selectedId = AccountCatalog.primaryId(in: accounts)
    }
}
