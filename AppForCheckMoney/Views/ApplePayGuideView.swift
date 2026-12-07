import SwiftUI
import UIKit

/// Step-by-step Shortcuts setup for silent Apple Pay logging.
struct ApplePayGuideView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    /// Screenshots are content-matched: list → Wallet pick → card → mapping → options.
    private let steps: [(number: Int, assetName: String?)] = [
        (1, nil),
        (2, "ApplePayGuideStep2"),
        (3, "ApplePayGuideStep3"),
        (4, "ApplePayGuideStep4"),
        (5, "ApplePayGuideStep5"),
        (6, nil),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                    Text(L10n.string("applePay.guideIntro"))
                        .font(.body)
                        .themeSecondary()
                        .fixedSize(horizontal: false, vertical: true)

                    Text(L10n.string("applePay.walletNote"))
                        .font(.footnote)
                        .themeTertiary()
                        .fixedSize(horizontal: false, vertical: true)

                    ForEach(steps, id: \.number) { step in
                        guideStep(number: step.number, assetName: step.assetName)
                    }

                    Text(L10n.string("applePay.duplicateNote"))
                        .font(.caption2)
                        .themeTertiary()
                        .fixedSize(horizontal: false, vertical: true)

                    GlassActionButton(
                        title: L10n.string("applePay.openShortcuts"),
                        systemImage: "arrow.up.forward.app"
                    ) {
                        openShortcutsApp()
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.vertical, AppTheme.spaceGroup)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .liquidScreen()
            .navigationTitle(L10n.string("applePay.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
        }
    }

    private func guideStep(number: Int, assetName: String?) -> some View {
        GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Text("\(number)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                        .frame(width: 24, height: 24)
                        .background {
                            Circle()
                                .fill(AppTheme.accent.opacity(0.18))
                        }
                        .accessibilityHidden(true)

                    Text(L10n.string("applePay.guideStep\(number)"))
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let assetName {
                    Image(assetName)
                        .resizable()
                        .scaledToFit()
                        .clipShape(AppTheme.continuousRect(AppTheme.radiusGroup))
                        .overlay {
                            AppTheme.continuousRect(AppTheme.radiusGroup)
                                .strokeBorder(
                                    AppTheme.hairline(colorScheme),
                                    lineWidth: AppTheme.borderWidth
                                )
                        }
                        .accessibilityLabel(L10n.string("applePay.guideStep\(number)"))
                }
            }
        }
    }

    private func openShortcutsApp() {
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url)
    }
}

#Preview {
    ApplePayGuideView()
}
