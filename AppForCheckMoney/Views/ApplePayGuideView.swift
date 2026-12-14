import SwiftUI
import UIKit

/// Short Apple Pay setup: build a Wallet Transaction automation that calls Record expense.
struct ApplePayGuideView: View {
    @Environment(\.dismiss) private var dismiss

    private var steps: [GuideStep] {
        [
            GuideStep(number: 1, textKey: "applePay.step1"),
            GuideStep(number: 2, textKey: "applePay.step2"),
            GuideStep(number: 3, textKey: "applePay.step3"),
            GuideStep(number: 4, textKey: "applePay.step4"),
            GuideStep(number: 5, textKey: "applePay.step5"),
            GuideStep(number: 6, textKey: "applePay.step6"),
        ]
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                L10n.text("applePay.guideIntro")
                    .font(.body)
                    .themeSecondary()
                    .fixedSize(horizontal: false, vertical: true)

                L10n.text("applePay.terminalOnlyNote")
                    .font(.footnote)
                    .themeTertiary()
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(steps) { step in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(step.number)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                            .frame(width: 24, height: 24)
                            .background {
                                Circle()
                                    .fill(AppTheme.accent.opacity(0.18))
                            }
                            .accessibilityHidden(true)

                        L10n.verbatim(L10n.string(step.textKey))
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(step.number). \(L10n.string(step.textKey))")
                }

                if let example = Self.exampleImage {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(uiImage: example)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 360)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(.secondary.opacity(0.25), lineWidth: 0.5)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(L10n.string("applePay.example.alt"))
                        L10n.text("applePay.example.caption")
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .accessibilityHidden(true)
                            .themeTertiary()
                            .frame(maxWidth: .infinity)
                    }
                }

                GlassActionButton(
                    title: L10n.string("applePay.openShortcuts"),
                    systemImage: "arrow.up.forward.app"
                ) {
                    openShortcutsApp()
                }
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

    /// Screenshot of a finished Wallet automation (build 101+ slot mapping).
    private static let exampleImage = UIImage(named: "ApplePayShortcutExample")

    private func openShortcutsApp() {
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url)
    }
}

private struct GuideStep: Identifiable {
    let number: Int
    let textKey: String
    var id: String { textKey }
}

/// Ready temp file for system share. Present with `.sheet(item:)` so the sheet
/// never opens empty while the file is still being built.
struct ExportSharePayload: Identifiable, Equatable {
    let id: UUID
    let url: URL

    init(url: URL) {
        self.id = UUID()
        self.url = url
    }
}

/// Shared share sheet (CSV / JSON / PNG file URL). Pass one ready file URL —
/// never a lazy `UIImage` plus URL (that yields two Telegram previews and a
/// blank sheet while PNG encodes).
struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

#Preview {
    NavigationStack {
        ApplePayGuideView()
            .environmentObject(AppSettingsStore.shared)
    }
}
