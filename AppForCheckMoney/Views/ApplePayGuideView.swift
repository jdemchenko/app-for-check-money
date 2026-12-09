import SwiftUI
import UIKit

/// Minimal Apple Pay setup: add signed shortcut → Wallet automation runs it.
/// Manual Record expense field-mapping lives under a collapsed fallback.
/// Expects to live inside a `NavigationStack` (sheet host or onboarding push).
struct ApplePayGuideView: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var isAddingCommand = false
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var statusNote: String?
    @State private var showManualFallback = false

    private var hasSignedShortcut: Bool {
        SignedShortcutAvailability.hasSignedBundledShortcut
    }

    /// Short primary steps after the shortcut is installed (incl. verify).
    private let quickSteps = [1, 2, 3, 4, 5]

    /// Manual field-mapping fallback (screenshots from the native Record expense path).
    private let fallbackSteps: [(number: Int, assetName: String?)] = [
        (1, "ApplePayGuideStep2"),
        (2, "ApplePayGuideStep3"),
        (3, "ApplePayGuideStep4"),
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

                Text(L10n.string("applePay.terminalOnlyNote"))
                    .font(.footnote)
                    .themeTertiary()
                    .fixedSize(horizontal: false, vertical: true)

                Text(L10n.string("applePay.deleteOldNote"))
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                GlassActionButton(
                    title: isAddingCommand
                        ? L10n.string("applePay.downloadWorking")
                        : L10n.string("applePay.addCommand"),
                    systemImage: "plus.app"
                ) {
                    addSignedCommand()
                }
                .disabled(isAddingCommand || !hasSignedShortcut)
                .opacity((isAddingCommand || !hasSignedShortcut) ? 0.7 : 1)

                if !hasSignedShortcut {
                    Text(L10n.string("applePay.downloadFallbackMessage"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                QuietSectionLabel(text: L10n.string("applePay.automationSection"))

                ForEach(quickSteps, id: \.self) { number in
                    quickStepRow(number: number)
                }

                GlassActionButton(
                    title: L10n.string("applePay.openShortcuts"),
                    systemImage: "arrow.up.forward.app"
                ) {
                    openShortcutsApp()
                }

                if let statusNote {
                    Text(statusNote)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(L10n.string("applePay.duplicateNote"))
                    .font(.caption2)
                    .themeTertiary()
                    .fixedSize(horizontal: false, vertical: true)

                DisclosureGroup(isExpanded: $showManualFallback) {
                    VStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                        Text(L10n.string("applePay.fallbackIntro"))
                            .font(.footnote)
                            .themeTertiary()
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)

                        ForEach(fallbackSteps, id: \.number) { step in
                            guideStep(
                                number: step.number,
                                textKey: "applePay.fallbackStep\(step.number)",
                                assetName: step.assetName
                            )
                        }
                    }
                } label: {
                    Text(L10n.string("applePay.fallbackTitle"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .tint(AppTheme.accent)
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

    private func quickStepRow(number: Int) -> some View {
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

            Text(L10n.string("applePay.quickStep\(number)"))
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func guideStep(number: Int, textKey: String, assetName: String?) -> some View {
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

                Text(L10n.string(textKey))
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
                    .accessibilityLabel(L10n.string(textKey))
            }
        }
    }

    /// One-tap: share/open the bundled signed shortcut (preferred), else site download.
    private func addSignedCommand() {
        guard !isAddingCommand else { return }
        guard hasSignedShortcut else { return }
        isAddingCommand = true
        statusNote = nil

        if let bundled = SignedShortcutAvailability.bundledSignedShortcutURL() {
            shareSignedBundled(bundled)
            return
        }

        Task {
            let pageOK = await Self.isHTTPReachable(Self.walletPageURL(for: settings))
            let fileOK = pageOK ? true : await Self.isHTTPReachable(Self.readyShortcutFileURL)
            await MainActor.run {
                if pageOK || fileOK {
                    UIApplication.shared.open(Self.walletPageURL(for: settings))
                } else {
                    statusNote = L10n.string("applePay.downloadFallbackMessage")
                }
                isAddingCommand = false
            }
        }
    }

    private func shareSignedBundled(_ bundled: URL) {
        // File name becomes the Shortcuts library name on import (without .shortcut).
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent(Self.shortcutFileName)
        do {
            if FileManager.default.fileExists(atPath: temp.path) {
                try FileManager.default.removeItem(at: temp)
            }
            try FileManager.default.copyItem(at: bundled, to: temp)
            shareURL = temp
            showShare = true
            statusNote = L10n.string("applePay.addCommandHint")
        } catch {
            statusNote = L10n.string("applePay.downloadFallbackMessage")
        }
        isAddingCommand = false
    }

    private func openShortcutsApp() {
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url)
    }

    /// Bundled / shared file name — Shortcuts lists it as «CheckMoney Apple Pay».
    static let shortcutFileName = "CheckMoney Apple Pay.shortcut"
    static let shortcutDisplayName = "CheckMoney Apple Pay"

    private static var readyShortcutFileURL: URL {
        let encoded = shortcutFileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
            ?? shortcutFileName
        return URL(string: "https://checkmoney.mellowapps.app/shortcuts/\(encoded)")!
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
            forResource: "CheckMoney Apple Pay",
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

/// Share sheet used by Apple Pay signed add-command (and History export).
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
