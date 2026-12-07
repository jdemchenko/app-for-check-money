import SwiftUI

/// First-launch quiet Liquid Glass onboarding (also re-openable from Settings).
struct OnboardingView: View {
    var onFinish: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var settings: AppSettingsStore
    @ObservedObject private var currencySettings = CurrencySettings.shared

    @State private var page = 0
    @State private var showApplePayGuide = false

    private let lastPageIndex = 4
    /// Room for custom page dots between content and the action button.
    private var dotsReserve: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 36 : 28
    }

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
                    .accessibilityHint(L10n.string("onboarding.skip"))
                }

                TabView(selection: $page) {
                    introPage.tag(0)
                    capturePage.tag(1)
                    applePayPage.tag(2)
                    privacyPage.tag(3)
                    startPage.tag(4)
                }
                // System dots sit inside the TabView and collide with glass cards —
                // we draw dots below the pages instead.
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(AppTheme.springFluid, value: page)

                pageDots
                    .frame(height: dotsReserve)
                    .padding(.top, 4)

                bottomBar
                    .padding(.horizontal, AppTheme.pageInset)
                    .padding(.top, 10)
                    .padding(.bottom, 20)
            }
            .safeAreaPadding(.bottom, 4)
        }
        .preferredColorScheme(settings.appearance.preferredColorScheme)
        .sheet(isPresented: $showApplePayGuide) {
            ApplePayGuideView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(settings.appearance.preferredColorScheme)
        }
    }

    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(0...lastPageIndex, id: \.self) { index in
                Circle()
                    .fill(index == page ? AppTheme.accent : Color.secondary.opacity(0.35))
                    .frame(width: index == page ? 8 : 6, height: index == page ? 8 : 6)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            String(format: L10n.string("onboarding.pageFormat"), page + 1, lastPageIndex + 1)
        )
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
        onboardingScrollCard {
            iconBadge("mic.fill")
            titleBlock(
                title: L10n.string("onboarding.v2.intro.title"),
                body: L10n.string("onboarding.v2.intro.body")
            )
        }
    }

    /// Numbered how-to steps (voice / widget / Siri) — scrollable, no Shortcuts/paste line.
    private var capturePage: some View {
        onboardingScrollCard {
            iconBadge("list.number")
            Text(L10n.string("onboarding.v2.capture.title"))
                .font(AppTheme.TypeScale.title2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)

            Text(L10n.string("onboarding.v2.capture.lead"))
                .font(AppTheme.TypeScale.callout)
                .multilineTextAlignment(.center)
                .themeSecondary()
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 4)

            VStack(alignment: .leading, spacing: 14) {
                numberedStep(1, L10n.string("onboarding.v2.capture.step1"))
                numberedStep(2, L10n.string("onboarding.v2.capture.step2"))
                numberedStep(3, L10n.string("onboarding.v2.capture.step3"))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var applePayPage: some View {
        onboardingScrollCard {
            iconBadge("wallet.pass.fill")
            titleBlock(
                title: L10n.string("onboarding.v2.applePay.title"),
                body: L10n.string("onboarding.v2.applePay.body")
            )

            Button {
                showApplePayGuide = true
            } label: {
                HStack(spacing: 8) {
                    Text(L10n.string("applePay.showSteps"))
                        .font(.body.weight(.semibold))
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .padding(.horizontal, 16)
                .background {
                    AppTheme.continuousRect(AppTheme.radiusControl)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.06))
                        .overlay {
                            AppTheme.continuousRect(AppTheme.radiusControl)
                                .strokeBorder(AppTheme.hairline(colorScheme), lineWidth: AppTheme.borderWidth)
                        }
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
    }

    private var privacyPage: some View {
        onboardingScrollCard {
            iconBadge("lock.shield.fill")
            titleBlock(
                title: L10n.string("onboarding.v2.privacy.title"),
                body: L10n.string("onboarding.v2.privacy.body")
            )
        }
    }

    private var startPage: some View {
        onboardingScrollCard {
            iconBadge("checkmark.circle.fill")
            titleBlock(
                title: L10n.string("onboarding.v2.start.title"),
                body: L10n.string("onboarding.v2.start.body")
            )
        }
    }

    // MARK: - Building blocks

    /// Centers the glass card when it fits the page; scrolls when Dynamic Type / small height overflows.
    private func onboardingScrollCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 16) {
                    content()
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 22)
                .frame(maxWidth: 420)
                .background {
                    AppTheme.continuousRect(AppTheme.radiusPanel)
                        .fill(.ultraThinMaterial)
                        .overlay {
                            AppTheme.continuousRect(AppTheme.radiusPanel)
                                .strokeBorder(AppTheme.hairline(colorScheme), lineWidth: AppTheme.borderWidth)
                        }
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.vertical, 12)
                // Fill the TabView page height so short cards sit vertically centered;
                // taller content (steps + accessibility sizes) still scrolls.
                .frame(
                    maxWidth: .infinity,
                    minHeight: geo.size.height,
                    alignment: .center
                )
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func iconBadge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 34, weight: .semibold))
            .foregroundStyle(AppTheme.accent)
            .frame(width: 68, height: 68)
            .background {
                Circle().fill(.ultraThinMaterial)
            }
            .accessibilityHidden(true)
    }

    private func titleBlock(title: String, body: String) -> some View {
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
        .frame(maxWidth: .infinity)
    }

    private func numberedStep(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
                .frame(width: 28, height: 28)
                .background {
                    Circle()
                        .fill(AppTheme.accent.opacity(colorScheme == .dark ? 0.28 : 0.16))
                }
                .accessibilityHidden(true)

            Text(text)
                .font(AppTheme.TypeScale.body)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(number). \(text)")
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
