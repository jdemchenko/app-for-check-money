import SwiftUI
import UIKit

/// Step-by-step Shortcuts setup: Wallet automation → native CheckMoney «Record expense».
/// Download is offered only when a signed (AEA1) shortcut is bundled / reachable.
/// Expects to live inside a `NavigationStack` (sheet host or onboarding push).
struct ApplePayGuideView: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var isOpeningDownload = false
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var downloadNote: String?

    /// Accurate screenshots for the native Record expense flow (not “Run Shortcut”).
    private let steps: [(number: Int, assetName: String?)] = [
        (1, "ApplePayGuideStep2"),
        (2, "ApplePayGuideStep3"),
        (3, "ApplePayGuideStep4"),
        (4, "ApplePayGuideStep5"),
        (5, nil),
    ]

    private var showsSignedDownload: Bool {
        SignedShortcutAvailability.hasSignedBundledShortcut
    }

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

                if showsSignedDownload {
                    QuietSectionLabel(text: L10n.string("applePay.downloadSection"))

                    Text(L10n.string("applePay.shortcutShareNote"))
                        .font(.footnote)
                        .themeTertiary()
                        .fixedSize(horizontal: false, vertical: true)

                    GlassActionButton(
                        title: isOpeningDownload
                            ? L10n.string("applePay.downloadWorking")
                            : L10n.string("applePay.downloadShortcut"),
                        systemImage: "arrow.down.app",
                        prominent: false
                    ) {
                        openReadyShortcut()
                    }
                    .disabled(isOpeningDownload)
                    .opacity(isOpeningDownload ? 0.7 : 1)

                    if let downloadNote {
                        Text(downloadNote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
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
        guard showsSignedDownload else { return }
        isOpeningDownload = true
        downloadNote = nil

        Task {
            let pageOK = await Self.isHTTPReachable(Self.walletPageURL(for: settings))
            let fileOK = pageOK ? true : await Self.isHTTPReachable(Self.readyShortcutFileURL)
            await MainActor.run {
                if pageOK || fileOK {
                    UIApplication.shared.open(Self.walletPageURL(for: settings))
                    isOpeningDownload = false
                } else if let bundled = SignedShortcutAvailability.bundledSignedShortcutURL() {
                    shareSignedBundled(bundled)
                } else {
                    downloadNote = L10n.string("applePay.downloadFallbackMessage")
                    isOpeningDownload = false
                }
            }
        }
    }

    private func shareSignedBundled(_ bundled: URL) {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("checkmoney-add-payment.shortcut")
        do {
            if FileManager.default.fileExists(atPath: temp.path) {
                try FileManager.default.removeItem(at: temp)
            }
            try FileManager.default.copyItem(at: bundled, to: temp)
            shareURL = temp
            showShare = true
            downloadNote = L10n.string("applePay.downloadFallbackShare")
        } catch {
            downloadNote = L10n.string("applePay.downloadFallbackMessage")
        }
        isOpeningDownload = false
    }

    private func openShortcutsApp() {
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url)
    }

    private static var readyShortcutFileURL: URL {
        URL(string: "https://checkmoney.mellowapps.app/shortcuts/checkmoney-add-payment.shortcut")!
    }

    private static func walletPageURL(for settings: AppSettingsStore) -> URL {
        let code = settings.preferredLanguage.localizationCode
            ?? Locale.autoupdatingCurrent.language.languageCode?.identifier
        if code == "en" {
            return URL(string: "https://checkmoney.mellowapps.app/en/wallet/")!
        }
        return URL(string: "https://checkmoney.mellowapps.app/wallet/")!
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

/// True only when the bundled `.shortcut` is Apple-signed (AEA1), never for unsigned bplist.
enum SignedShortcutAvailability {
    private static let aea1 = Data([0x41, 0x45, 0x41, 0x31]) // "AEA1"

    static var hasSignedBundledShortcut: Bool {
        bundledSignedShortcutURL() != nil
    }

    static func bundledSignedShortcutURL() -> URL? {
        guard let url = Bundle.main.url(
            forResource: "checkmoney-add-payment",
            withExtension: "shortcut"
        ) else { return nil }
        guard isSignedShortcutFile(at: url) else { return nil }
        return url
    }

    static func isSignedShortcutFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let magic = handle.readData(ofLength: 4)
        return magic == aea1
    }
}

/// Share sheet used by Apple Pay signed fallback (and History export).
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
