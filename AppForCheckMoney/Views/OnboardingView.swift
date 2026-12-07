import SwiftUI

/// First-launch quiet Liquid Glass onboarding (also re-openable from Settings).
struct OnboardingView: View {
    var onFinish: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var settings: AppSettingsStore
    @ObservedObject private var currencySettings = CurrencySettings.shared

    @State private var page = 0
    @State private var showApplePayGuide = false

    private let lastPageIndex = 4

    var body: some View {
        ZStack {
            AtmosphereBackground()
            Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer(minLength: 0)
                    Button(L10n.string("onboarding.skip")) {
                        finish()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, AppTheme.pageInset)
                    .padding(.top, 12)
                }

                TabView(selection: $page) {
                    introPage.tag(0)
                    capturePage.tag(1)
                    applePayPage.tag(2)
                    privacyPage.tag(3)
                    startPage.tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .animation(AppTheme.springFluid, value: page)

                bottomBar
                    .padding(.horizontal, AppTheme.pageInset)
                    .padding(.bottom, 28)
                    .padding(.top, 8)
            }
        }
        .preferredColorScheme(settings.appearance.preferredColorScheme)
        .sheet(isPresented: $showApplePayGuide) {
            ApplePayGuideView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(settings.appearance.preferredColorScheme)
        }
    }

    private var bottomBar: some View {
        Group {
            if page < lastPageIndex {
                GlassActionButton(title: L10n.string("onboarding.next")) {
                    withAnimation(AppTheme.springFluid) {
                        page = min(lastPageIndex, page + 1)
                    }
                }
            } else {
                GlassActionButton(title: L10n.string("onboarding.start")) {
                    finish()
                }
            }
        }
    }

    // MARK: - Pages

    private var introPage: some View {
        onboardingCard(
            symbol: "mic.fill",
            title: L10n.string("onboarding.v2.intro.title"),
            body: L10n.string("onboarding.v2.intro.body")
        )
    }

    private var capturePage: some View {
        onboardingCard(
            symbol: "square.grid.2x2.fill",
            title: L10n.string("onboarding.v2.capture.title"),
            body: L10n.string("onboarding.v2.capture.body")
        )
    }

    private var applePayPage: some View {
        VStack(spacing: 18) {
            onboardingCard(
                symbol: "wallet.pass.fill",
                title: L10n.string("onboarding.v2.applePay.title"),
                body: L10n.string("onboarding.v2.applePay.body")
            )
            Button {
                showApplePayGuide = true
            } label: {
                HStack(spacing: 8) {
                    Text(L10n.string("applePay.showSteps"))
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background {
                    AppTheme.continuousRect(AppTheme.radiusControl)
                        .fill(.ultraThinMaterial)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, AppTheme.pageInset)
        }
    }

    private var privacyPage: some View {
        onboardingCard(
            symbol: "lock.shield.fill",
            title: L10n.string("onboarding.v2.privacy.title"),
            body: L10n.string("onboarding.v2.privacy.body")
        )
    }

    private var startPage: some View {
        onboardingCard(
            symbol: "checkmark.circle.fill",
            title: L10n.string("onboarding.v2.start.title"),
            body: L10n.string("onboarding.v2.start.body")
        )
    }

    private func onboardingCard(symbol: String, title: String, body: String) -> some View {
        VStack(spacing: 20) {
            Spacer(minLength: 12)
            Image(systemName: symbol)
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 72, height: 72)
                .background {
                    Circle().fill(.ultraThinMaterial)
                }

            VStack(spacing: 10) {
                Text(title)
                    .font(AppTheme.TypeScale.title2)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                Text(body)
                    .font(AppTheme.TypeScale.body)
                    .multilineTextAlignment(.center)
                    .themeSecondary()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 8)

            Spacer(minLength: 12)
        }
        .padding(24)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, AppTheme.pageInset)
        .background {
            AppTheme.continuousRect(AppTheme.radiusPanel)
                .fill(.ultraThinMaterial)
                .overlay {
                    AppTheme.continuousRect(AppTheme.radiusPanel)
                        .strokeBorder(AppTheme.hairline(colorScheme), lineWidth: AppTheme.borderWidth)
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.vertical, 24)
        }
    }

    private func finish() {
        // Quiet defaults for first launch; bare-ruble prompt may still appear after.
        if !UserDefaults.standard.bool(forKey: "settings.onboarding.currencyTouched") {
            currencySettings.entryCurrency = .byn
            currencySettings.displayCurrency = .byn
        }
        currencySettings.applyBareRubleDefaultIfNeeded()
        onFinish()
    }
}

#Preview {
    OnboardingView(onFinish: {})
        .environmentObject(AppSettingsStore.shared)
}
