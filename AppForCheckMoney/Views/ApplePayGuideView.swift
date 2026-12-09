import SwiftUI
import UIKit

/// Step-by-step Shortcuts setup for silent Apple Pay logging.
/// Expects to live inside a `NavigationStack` (sheet host or onboarding push).
struct ApplePayGuideView: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var isOpeningDownload = false
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var fallbackMessage: String?

    /// Site download page for the branded CheckMoney Wallet shortcut (not the automation).
    /// EN → `/en/wallet/`; otherwise `/wallet/`. Live Pages needs PR #31 merged to `main`.
    private var readyShortcutURL: URL {
        let code = settings.preferredLanguage.localizationCode
            ?? Locale.autoupdatingCurrent.language.languageCode?.identifier
        if code == "en" {
            return URL(string: "https://checkmoney.mellowapps.app/en/wallet/")!
        }
        return URL(string: "https://checkmoney.mellowapps.app/wallet/")!
    }

    /// Direct file URL once Pages deploys `site/shortcuts/` from `main`.
    private var readyShortcutFileURL: URL {
        URL(string: "https://checkmoney.mellowapps.app/shortcuts/checkmoney-add-payment.shortcut")!
    }

    /// Automation-only steps after the ready shortcut is installed.
    private let steps: [(number: Int, assetName: String?)] = [
        (1, "ApplePayGuideStep2"),
        (2, "ApplePayGuideStep3"),
        (3, nil),
        (4, "ApplePayGuideStep5"),
        (5, nil),
    ]

    var body: some View {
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

                Text(L10n.string("applePay.shortcutShareNote"))
                    .font(.footnote)
                    .themeTertiary()
                    .fixedSize(horizontal: false, vertical: true)

                GlassActionButton(
                    title: isOpeningDownload
                        ? L10n.string("applePay.downloadWorking")
                        : L10n.string("applePay.downloadShortcut"),
                    systemImage: "arrow.down.app"
                ) {
                    openReadyShortcut()
                }
                .disabled(isOpeningDownload)
                .opacity(isOpeningDownload ? 0.7 : 1)

                if let fallbackMessage {
                    Text(fallbackMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                QuietSectionLabel(text: L10n.string("applePay.automationSection"))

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
        .navigationTitle(L10n.string("applePay.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close")) { dismiss() }
            }
        }
        .sheet(isPresented: $showShare) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
    }

    private func guideStep(number: Int, assetName: String?) -> some View {
        Group {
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

    private func openReadyShortcut() {
        guard !isOpeningDownload else { return }
        isOpeningDownload = true
        fallbackMessage = nil

        Task {
            let pageOK = await Self.isHTTPReachable(readyShortcutURL)
            let fileOK: Bool
            if pageOK {
                fileOK = true
            } else {
                fileOK = await Self.isHTTPReachable(readyShortcutFileURL)
            }
            let reachable = pageOK || fileOK
            await MainActor.run {
                if reachable {
                    UIApplication.shared.open(readyShortcutURL)
                    isOpeningDownload = false
                } else {
                    shareBundledShortcutFallback()
                }
            }
        }
    }

    private func shareBundledShortcutFallback() {
        if let bundled = Self.bundledShortcutURL() {
            // Copy to a temp URL so the share sheet gets a writable file name.
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("checkmoney-add-payment.shortcut")
            do {
                if FileManager.default.fileExists(atPath: temp.path) {
                    try FileManager.default.removeItem(at: temp)
                }
                try FileManager.default.copyItem(at: bundled, to: temp)
                shareURL = temp
                showShare = true
                fallbackMessage = L10n.string("applePay.downloadFallbackShare")
            } catch {
                fallbackMessage = L10n.string("applePay.downloadFallbackMessage")
            }
        } else {
            fallbackMessage = L10n.string("applePay.downloadFallbackMessage")
        }
        isOpeningDownload = false
    }

    private func openShortcutsApp() {
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url)
    }

    private static func bundledShortcutURL() -> URL? {
        Bundle.main.url(
            forResource: "checkmoney-add-payment",
            withExtension: "shortcut"
        )
    }

    private static func isHTTPReachable(_ url: URL) async -> Bool {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 4
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            return (200..<400).contains(http.statusCode)
        } catch {
            return false
        }
    }
}

/// Share sheet used by Apple Pay fallback (and History export).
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
