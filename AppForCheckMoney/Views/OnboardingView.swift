import SwiftUI
import UIKit

/// First-launch quiet Liquid Glass onboarding (also re-openable from Settings).
struct OnboardingView: View {
    var onFinish: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var settings: AppSettingsStore
    @ObservedObject private var currencySettings = CurrencySettings.shared

    @State private var page = 0
    @State private var showApplePayGuide = false

    private let lastPageIndex = 4
    @State private var speechLanguage = SpeechRecognitionLanguage.current
    /// Room for custom page dots between content and the action button.
    private var dotsReserve: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 36 : 28
    }

    var body: some View {
        // Own stack so Apple Pay guide can push without a nested sheet
        // (sheet-inside-Settings fullScreenCover was dismissing / resetting onboarding).
        NavigationStack {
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
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(minHeight: AppTheme.touchMin)
                        .padding(.horizontal, AppTheme.pageInset)
                        .contentShape(Rectangle())
                        .accessibilityHint(L10n.string("onboarding.skip"))
                    }

                    // Measure the TabView slot from outside: page-style TabView sizes each
                    // page to its content, so a GeometryReader *inside* a page often sees
                    // ~content height and vertical centering has no room to work.
                    GeometryReader { geo in
                        let pageMinHeight = max(geo.size.height, 1)
                        TabView(selection: $page) {
                            introPage(minHeight: pageMinHeight).tag(0)
                            capturePage(minHeight: pageMinHeight).tag(1)
                            speechLanguagePage(minHeight: pageMinHeight).tag(2)
                            applePayPage(minHeight: pageMinHeight).tag(3)
                            startPage(minHeight: pageMinHeight).tag(4)
                        }
                        // System dots sit inside the TabView and collide with glass cards -
                        // we draw dots below the pages instead.
                        .tabViewStyle(.page(indexDisplayMode: .never))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(reduceMotion ? nil : AppTheme.springFluid, value: page)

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
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showApplePayGuide) {
                ApplePayGuideView()
                    .checkMoneyAppearance(settings)
            }
        }
        .checkMoneyAppearance(settings)
    }

    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(0...lastPageIndex, id: \.self) { index in
                Capsule()
                    .fill(index == page ? AppTheme.accent : Color.secondary.opacity(0.35))
                    .frame(width: index == page ? 20 : 7, height: 7)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : AppTheme.springSnappy, value: page)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            String(format: L10n.string("onboarding.pageFormat"), page + 1, lastPageIndex + 1)
        )
    }

    private var bottomBar: some View {
        Group {
            if page < lastPageIndex {
                GlassActionButton(title: L10n.string("onboarding.next")) {
                    withAnimation(reduceMotion ? nil : AppTheme.springFluid) {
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

    /// The signature moment: «кофе 5» becomes a saved row in front of the user.
    private func introPage(minHeight: CGFloat) -> some View {
        onboardingScrollCard(minHeight: minHeight) {
            titleBlock(
                title: L10n.string("onboarding.v3.demo.title"),
                body: L10n.string("onboarding.v3.demo.body")
            )
            OnboardingVoiceDemo()
        }
    }

    /// Numbered how-to steps (voice / widget / Siri) - scrollable, no Shortcuts/paste line.
    private func capturePage(minHeight: CGFloat) -> some View {
        onboardingScrollCard(minHeight: minHeight) {
            iconBadge("list.number")
            L10n.text("onboarding.v2.capture.title")
                .font(AppTheme.TypeScale.title2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)

            L10n.text("onboarding.v2.capture.lead")
                .font(AppTheme.TypeScale.callout)
                .multilineTextAlignment(.center)
                .themeSecondary()
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 4)

            VStack(alignment: .leading, spacing: 14) {
                numberedStep(1, L10n.string("onboarding.v2.capture.step1"))
                numberedStep(2, L10n.string("onboarding.v2.capture.step2"))
                numberedStep(3, SiriPhraseHint.body())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func speechLanguagePage(minHeight: CGFloat) -> some View {
        onboardingScrollCard(minHeight: minHeight) {
            iconBadge("waveform")
            titleBlock(
                title: L10n.string("onboarding.speechLang.title"),
                body: L10n.string("onboarding.speechLang.body")
            )
            VStack(spacing: 10) {
                ForEach(SpeechRecognitionLanguage.allCases) { option in
                    Button {
                        speechLanguage = option
                        SpeechRecognitionLanguage.select(option)
                        Haptics.selection()
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: speechLanguage == option ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(speechLanguage == option ? AppTheme.accent : Color.secondary)
                                .frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.string(option.titleKey))
                                    .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                Text(L10n.string(option.subtitleKey))
                                    .font(AppTheme.TypeScale.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background {
                            AppTheme.continuousRect(AppTheme.radiusControl)
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    AppTheme.continuousRect(AppTheme.radiusControl)
                                        .strokeBorder(
                                            speechLanguage == option
                                                ? AppTheme.accent.opacity(0.35)
                                                : AppTheme.hairline(colorScheme),
                                            lineWidth: AppTheme.borderWidth
                                        )
                                }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.string(option.titleKey))
                    .accessibilityAddTraits(speechLanguage == option ? .isSelected : [])
                }
            }
            .padding(.top, 8)
        }
    }

    private func applePayPage(minHeight: CGFloat) -> some View {
        onboardingScrollCard(minHeight: minHeight) {
            iconBadge("wallet.pass.fill")
            titleBlock(
                title: L10n.string("onboarding.v2.applePay.title"),
                body: L10n.string("onboarding.v2.applePay.body")
            )

            Button {
                showApplePayGuide = true
            } label: {
                HStack(spacing: 8) {
                    L10n.text("applePay.showSteps")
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

    private func startPage(minHeight: CGFloat) -> some View {
        onboardingScrollCard(minHeight: minHeight) {
            iconBadge("checkmark.circle.fill")
            titleBlock(
                title: L10n.string("onboarding.v2.start.title"),
                body: L10n.string("onboarding.v2.start.body")
            )
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.title3)
                    .foregroundStyle(AppTheme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    L10n.text("onboarding.v2.privacy.title")
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                    L10n.text("onboarding.v2.privacy.body")
                        .font(AppTheme.TypeScale.footnote)
                        .themeSecondary()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .background {
                AppTheme.continuousRect(AppTheme.radiusControl)
                    .fill(Color(.tertiarySystemFill))
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Building blocks

    /// Centers the glass card in the measured TabView slot; scrolls when content is taller.
    private func onboardingScrollCard<Content: View>(
        minHeight: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ScrollView {
            glassCard(content: content)
                .frame(maxWidth: .infinity)
                .frame(minHeight: minHeight, alignment: .center)
        }
        .tabRootScrollFit()
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func glassCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 16) {
            content()
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 22)
        .frame(maxWidth: 420)
        .background {
            AppTheme.continuousRect(AppTheme.radiusGroup)
                .fill(Color(.secondarySystemGroupedBackground))
        }
        .padding(.horizontal, AppTheme.pageInset)
        .padding(.vertical, 12)
    }

    private func iconBadge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 34, weight: .semibold))
            .foregroundStyle(AppTheme.accent)
            .frame(width: 68, height: 68)
            .background {
                Circle().fill(Color(.secondarySystemFill))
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
        // Persist the speech language chosen on the dedicated page (or Auto default).
        SpeechRecognitionLanguage.select(speechLanguage)
        onFinish()
    }
}

/// First-run demo: tap the mic, watch «кофе 5» turn into a saved row. Nothing is written,
/// and no microphone or speech permission is asked here.
private struct OnboardingVoiceDemo: View {
    private enum Stage {
        case idle
        case listening
        case saved
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var morph

    @State private var stage: Stage = .idle
    @State private var typed = ""
    @State private var spentToday: Double = 0
    @State private var run: Task<Void, Never>?

    private static let demoAmount: Double = 5

    private var phrase: String { L10n.string("onboarding.demo.phrase") }

    var body: some View {
        VStack(spacing: 18) {
            micButton

            ZStack {
                switch stage {
                case .idle:
                    L10n.text("onboarding.demo.tap")
                        .font(AppTheme.TypeScale.footnote.weight(.medium))
                        .themeTertiary()
                        .transition(.opacity)
                case .listening:
                    phraseBubble
                case .saved:
                    resultRow
                }
            }
            .frame(maxWidth: .infinity, minHeight: 72)

            todayLine
                .opacity(stage == .saved ? 1 : 0)
                .accessibilityHidden(stage != .saved)

            if stage == .saved {
                HStack(spacing: 12) {
                    L10n.text("onboarding.demo.done")
                        .font(AppTheme.TypeScale.footnote)
                        .themeSecondary()
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(L10n.string("onboarding.demo.replay")) {
                        play()
                    }
                    .font(AppTheme.TypeScale.footnote.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(minHeight: AppTheme.touchMin)
                }
                .transition(.opacity)
            }
        }
        .padding(.top, 4)
        .onAppear(perform: showFinalStateForScreenshotsIfNeeded)
        .onDisappear { run?.cancel() }
    }

    private var micButton: some View {
        Button(action: play) {
            Image(systemName: stage == .listening ? "waveform" : "mic.fill")
                .font(.system(size: 30, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.variableColor.iterative, isActive: stage == .listening && !reduceMotion)
                .quietInteractiveGlassCircle(listening: stage == .listening)
                .scaleEffect(stage == .listening && !reduceMotion ? 1.05 : 1)
                .animation(AppTheme.springSnappy, value: stage)
        }
        .buttonStyle(QuietPressButtonStyle(pressedScale: 0.95))
        .accessibilityLabel(L10n.string("onboarding.demo.a11yLabel"))
        .accessibilityHint(L10n.string("onboarding.demo.a11yHint"))
    }

    private var phraseBubble: some View {
        Text("«" + typed + "»")
            .font(AppTheme.TypeScale.title3)
            .foregroundStyle(.primary)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background {
                AppTheme.continuousRect(AppTheme.radiusGroup)
                    .fill(Color(.tertiarySystemFill))
                    .matchedGeometryEffect(id: "card", in: morph)
            }
            .transition(.opacity)
            .accessibilityLabel(typed)
    }

    private var resultRow: some View {
        HStack(spacing: AppTheme.spaceItem) {
            CategoryGlyph(symbolName: "fork.knife", colorHex: "8E8E93", size: 36)
            VStack(alignment: .leading, spacing: 2) {
                L10n.text("onboarding.demo.category")
                    .font(AppTheme.TypeScale.body.weight(.medium))
                Text(phrase + " · " + L10n.string("date.today"))
                    .font(AppTheme.TypeScale.footnote)
                    .themeSecondary()
            }
            Spacer(minLength: 8)
            BynText(
                "−" + MoneyFormat.currency(Self.demoAmount, code: .byn),
                style: .body,
                weight: .semibold,
                monospacedDigit: true
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            AppTheme.continuousRect(AppTheme.radiusGroup)
                .fill(AppTheme.accent.opacity(colorScheme == .dark ? 0.18 : 0.10))
                .overlay {
                    AppTheme.continuousRect(AppTheme.radiusGroup)
                        .strokeBorder(AppTheme.selectionStroke(colorScheme), lineWidth: AppTheme.borderWidth)
                }
                .matchedGeometryEffect(id: "card", in: morph)
        }
        .transition(.opacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenResult)
    }

    private var todayLine: some View {
        HStack {
            L10n.text("onboarding.demo.today")
                .font(AppTheme.TypeScale.footnote.weight(.medium))
                .themeSecondary()
            Spacer(minLength: 8)
            BynText(
                MoneyFormat.currency(spentToday, code: .byn),
                style: .footnote,
                weight: .semibold,
                monospacedDigit: true
            )
            .contentTransition(reduceMotion ? .identity : .numericText(value: spentToday))
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            L10n.string("onboarding.demo.today") + ", " + MoneyFormat.spoken(spentToday, code: .byn)
        )
    }

    private var spokenResult: String {
        L10n.string("onboarding.demo.category") + ", "
            + L10n.string("a11y.expense") + " "
            + MoneyFormat.spoken(Self.demoAmount, code: .byn)
    }

    private func play() {
        run?.cancel()
        Haptics.micDown()
        if reduceMotion {
            typed = phrase
            spentToday = Self.demoAmount
            withAnimation(.easeOut(duration: 0.2)) { stage = .saved }
            Haptics.saved()
            announceResult()
            return
        }
        typed = ""
        spentToday = 0
        withAnimation(AppTheme.springSnappy) { stage = .listening }
        Haptics.prepare()
        run = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            for character in phrase {
                guard !Task.isCancelled else { return }
                typed.append(character)
                try? await Task.sleep(for: .milliseconds(95))
            }
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            Haptics.micUp()
            withAnimation(AppTheme.springFluid) { stage = .saved }
            Haptics.saved()
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            withAnimation(AppTheme.springSnappy) { spentToday = Self.demoAmount }
            announceResult()
        }
    }

    private func announceResult() {
        guard UIAccessibility.isVoiceOverRunning else { return }
        let text = L10n.string("onboarding.demo.a11yDone") + " " + spokenResult
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    private func showFinalStateForScreenshotsIfNeeded() {
        #if DEBUG
        guard UserDefaults.standard.bool(forKey: "screenshotOnboardingDemo") else { return }
        typed = phrase
        spentToday = Self.demoAmount
        stage = .saved
        #endif
    }
}

#Preview {
    OnboardingView(onFinish: {})
        .environmentObject(AppSettingsStore.shared)
}
