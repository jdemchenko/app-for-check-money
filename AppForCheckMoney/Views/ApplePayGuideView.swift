import SwiftUI
import UIKit

/// Short Apple Pay setup: add «CheckMoney Apple Pay» → Wallet automation → Run Shortcut.
/// Guide copy tells users to map Transaction Amount / Merchant / Currency Code / Card
/// into Record expense so the automation never shows «What amount?» on a real terminal pay.
/// Real phone screenshots only where we have them; other steps are text + empty slots.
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

    /// One action per step. `assetName` only when a real screenshot is shipped.
    private var primarySteps: [GuideStep] {
        [
            GuideStep(number: 1, textKey: "applePay.step1", assetName: nil, slotKey: nil),
            GuideStep(number: 2, textKey: "applePay.step2", assetName: nil, slotKey: "applePay.slot.addCommand"),
            GuideStep(number: 3, textKey: "applePay.step3", assetName: nil, slotKey: "applePay.slot.automationTab"),
            GuideStep(number: 4, textKey: "applePay.step4", assetName: nil, slotKey: "applePay.slot.transaction"),
            GuideStep(number: 5, textKey: "applePay.step5", assetName: nil, slotKey: "applePay.slot.pickCard"),
            GuideStep(number: 6, textKey: "applePay.step6", assetName: nil, slotKey: "applePay.slot.searchRun"),
            GuideStep(
                number: 7,
                textKey: "applePay.step7",
                assetName: "ApplePayGuideAutomation",
                slotKey: nil
            ),
            GuideStep(
                number: 8,
                textKey: "applePay.step8",
                assetName: "ApplePayGuidePermission",
                slotKey: nil
            ),
            GuideStep(number: 9, textKey: "applePay.step9", assetName: nil, slotKey: nil),
        ]
    }

    private var verifySteps: [GuideStep] {
        [
            GuideStep(
                number: 1,
                textKey: "applePay.verifyAmount",
                assetName: "ApplePayGuideManualAmount",
                slotKey: nil
            ),
            GuideStep(
                number: 2,
                textKey: "applePay.verifyCurrency",
                assetName: "ApplePayGuideManualCurrency",
                slotKey: nil
            ),
        ]
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                Text(L10n.string("applePay.guideIntro"))
                    .font(.body)
                    .themeSecondary()
                    .fixedSize(horizontal: false, vertical: true)

                Text(L10n.string("applePay.terminalOnlyNote"))
                    .font(.footnote)
                    .themeTertiary()
                    .fixedSize(horizontal: false, vertical: true)

                Text(L10n.string("applePay.iconNote"))
                    .font(.footnote)
                    .themeTertiary()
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

                QuietSectionLabel(text: L10n.string("applePay.stepsSection"))

                ForEach(primarySteps) { step in
                    guideStepRow(step)
                }

                GlassActionButton(
                    title: L10n.string("applePay.openShortcuts"),
                    systemImage: "arrow.up.forward.app"
                ) {
                    openShortcutsApp()
                }

                QuietSectionLabel(text: L10n.string("applePay.verifySection"))

                Text(L10n.string("applePay.verifyIntro"))
                    .font(.footnote)
                    .themeTertiary()
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(verifySteps) { step in
                    guideStepRow(step)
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
                    VStack(alignment: .leading, spacing: AppTheme.spaceItem) {
                        Text(L10n.string("applePay.fallbackIntro"))
                            .font(.footnote)
                            .themeTertiary()
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)

                        Text(L10n.string("applePay.fallbackStep1"))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L10n.string("applePay.fallbackStep2"))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L10n.string("applePay.fallbackStep3"))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L10n.string("applePay.fallbackStep4"))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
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

    private func guideStepRow(_ step: GuideStep) -> some View {
        VStack(alignment: .leading, spacing: 10) {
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

                Text(L10n.string(step.textKey))
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let assetName = step.assetName {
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
                    .accessibilityLabel(L10n.string(step.textKey))
            } else if let slotKey = step.slotKey {
                GuideScreenshotSlot(label: L10n.string(slotKey))
            }
        }
    }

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

private struct GuideStep: Identifiable {
    let number: Int
    let textKey: String
    let assetName: String?
    let slotKey: String?

    var id: String { textKey }
}

/// Empty dashed slot for a future real screenshot — never loads a missing Image asset.
private struct GuideScreenshotSlot: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
            .padding(.vertical, 28)
            .background {
                RoundedRectangle(cornerRadius: AppTheme.radiusGroup, style: .continuous)
                    .strokeBorder(
                        Color.secondary.opacity(0.35),
                        style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                    )
            }
            .accessibilityLabel(label)
    }
}

enum SignedShortcutAvailability {
    private static let aea1 = Data([0x41, 0x45, 0x41, 0x31])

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
