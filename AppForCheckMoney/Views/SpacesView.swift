import SwiftUI
import SwiftData

/// Spaces / family shell is not part of the App Store surface yet.
/// File kept in the Xcode project; UI intentionally empty so unfinished
/// experimental sync / invite chrome never appears to users.
struct SpacesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        let _ = locale
        NavigationStack {
            VStack(spacing: 12) {
                Text(L10n.string("icloud.hint.short"))
                    .font(.footnote)
                    .themeTertiary()
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppTheme.pageInset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .navigationTitle(L10n.string("space.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
        }
    }
}
