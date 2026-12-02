import SwiftUI

/// Cold-launch "Speech + stack" splash intro → Home.
/// Spec: pure black canvas, teal #5EC4C4, studio mic + ripples, speech line, 3-card stack + folder bases,
/// ~7s timeline ending on checkmark → Home. Tap anywhere skips/accelerates immediately to Home.
/// Reduce Motion → instant skip (LaunchWowStore skips overlay; defense-in-depth inside this view too).
struct LaunchWowOverlay: View {
    var mode: LaunchWowStore.Phase
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var micActive = false
    @State private var micDone = false
    @State private var rippleStartDate: Date?
    @State private var ripplesStopped = false
    @State private var baseShown: [Bool] = [false, false, false]
    @State private var chunkShown: [Bool] = [false, false, false]
    @State private var cardShown: [Bool] = [false, false, false]
    @State private var speechHidden = false
    @State private var stackHidden = false
    @State private var checkVisible = false
    @State private var checkOvershoot = false
    @State private var overlayOpacity: Double = 1
    @State private var isDismissing = false
    @State private var hasFinished = false
    @State private var timelineTask: Task<Void, Never>?

    private enum Palette {
        static let background = Color.black
        static let teal = Color(hex: "5EC4C4")
        static let micIdle = Color(hex: "6E6E73")
        static let muted = Color(hex: "8A8A8E")
        static let card = Color(hex: "1C1C1E")
        static let folderBase1 = Color(hex: "141416")
        static let folderBase2 = Color(hex: "18181A")
        static let folderBase3 = Color(hex: "1C1C1E")
    }

    private struct SplashCardItem {
        let speechPrefix: String
        let name: String
        let amount: String
        let icon: SplashCardIconShape.Kind
    }

    private static let items: [SplashCardItem] = [
        SplashCardItem(speechPrefix: "кофе ", name: "кофе", amount: "12 Br", icon: .coffee),
        SplashCardItem(speechPrefix: ", такси ", name: "такси", amount: "890 ₽", icon: .taxi),
        SplashCardItem(speechPrefix: ", обед ", name: "обед", amount: "18 €", icon: .lunch),
    ]

    private var isMicTeal: Bool { micActive && !micDone }

    private var checkScale: CGFloat {
        guard checkVisible else { return 0.4 }
        return checkOvershoot ? 1.08 : 1.0
    }

    var body: some View {
        ZStack {
            Palette.background
                .ignoresSafeArea()

            VStack(spacing: 22) {
                speechLine
                micCluster
                cardStack
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .ignoresSafeArea()
        .opacity(overlayOpacity)
        .allowsHitTesting(mode == .cold && !isDismissing)
        .onTapGesture {
            skipToHome()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("app.name"))
        .accessibilityHint(L10n.string("splash.skipHint"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            skipToHome()
        }
        .onAppear {
            startSequence()
        }
        .onDisappear {
            timelineTask?.cancel()
            timelineTask = nil
            if isDismissing && !hasFinished {
                completeOnce()
            }
        }
        .onChange(of: reduceMotion) { _, isReduced in
            if isReduced {
                dismissImmediately()
            }
        }
    }

    // MARK: - Subviews

    private var speechLine: some View {
        HStack(spacing: 0) {
            ForEach(Array(Self.items.enumerated()), id: \.offset) { index, item in
                HStack(spacing: 0) {
                    Text(item.speechPrefix)
                        .font(.system(size: 12.5, weight: .medium))
                        .tracking(-0.19)
                        .foregroundStyle(Palette.muted)
                    Text(item.amount)
                        .font(.system(size: 12.5, weight: .semibold))
                        .tracking(-0.19)
                        .foregroundStyle(Palette.teal)
                }
                .opacity(chunkShown[index] ? 1 : 0)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.82)
        .frame(maxWidth: 320, minHeight: 22)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .opacity(speechHidden ? 0 : 1)
        .offset(y: speechHidden ? -6 : 0)
    }

    private var micCluster: some View {
        ZStack {
            ripplesLayer
                .opacity(isMicTeal ? 1 : 0)
                .animation(Self.easeCurve(0.45), value: isMicTeal)

            Circle()
                .stroke(Palette.teal, lineWidth: 3)
                .blur(radius: 8)
                .opacity(isMicTeal ? 0.30 : 0)

            Circle()
                .stroke(isMicTeal ? Palette.teal : Palette.micIdle, lineWidth: 1.5)
                .shadow(color: isMicTeal ? Palette.teal.opacity(0.28) : .clear, radius: 9)

            StudioMicIcon(
                color: isMicTeal ? Palette.teal : Palette.micIdle,
                glowing: isMicTeal
            )
            .frame(width: 30, height: 40)
        }
        .frame(width: 78, height: 78)
        .overlay(alignment: .topTrailing) {
            SplashCheckmarkShape()
                .stroke(
                    Palette.teal,
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 20, height: 20)
                .shadow(color: Palette.teal.opacity(0.5), radius: 4)
                .opacity(checkVisible ? 1 : 0)
                .scaleEffect(checkScale)
                .rotationEffect(.degrees(checkVisible ? 0 : -12))
                .offset(x: 3, y: -1)
        }
    }

    @ViewBuilder
    private var ripplesLayer: some View {
        let paused = rippleStartDate == nil || ripplesStopped || isDismissing
        TimelineView(.animation(paused: paused)) { context in
            ZStack {
                ForEach(0..<3, id: \.self) { index in
                    let state = rippleState(at: context.date, ringIndex: index)
                    Circle()
                        .stroke(Palette.teal, lineWidth: 1.5)
                        .scaleEffect(state.scale)
                        .opacity(state.opacity)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private var cardStack: some View {
        ZStack(alignment: .bottom) {
            folderBase(width: 152, bottom: 0, fill: Palette.folderBase1, shown: baseShown[0])
                .zIndex(1)
            folderBase(width: 158, bottom: 4, fill: Palette.folderBase2, shown: baseShown[1])
                .zIndex(2)
            folderBase(width: 164, bottom: 8, fill: Palette.folderBase3, shown: baseShown[2])
                .zIndex(3)

            ForEach(Array(Self.items.enumerated()), id: \.offset) { index, item in
                let shown = cardShown[index]
                let settleY: CGFloat = -CGFloat(index) * 11
                let settleRotation: Double = Double(index - 1) * 1.1

                splashCard(item)
                    .opacity(shown ? 1 : 0)
                    .scaleEffect(shown ? 1.0 : 0.94)
                    .rotationEffect(.degrees(shown ? settleRotation : -2.0))
                    .offset(y: -12 + (shown ? settleY : -36))
                    .zIndex(10 + Double(index))
            }
        }
        .frame(width: 168, height: 92)
        .opacity(stackHidden ? 0 : 1)
        .offset(y: stackHidden ? 8 : 0)
    }

    private func folderBase(width: CGFloat, bottom: CGFloat, fill: Color, shown: Bool) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(fill)
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.04), lineWidth: 1)
            }
            .frame(width: width, height: 32)
            .opacity(shown ? 1 : 0)
            .offset(y: -bottom + (shown ? 0 : 5))
    }

    private func splashCard(_ item: SplashCardItem) -> some View {
        HStack(spacing: 8) {
            SplashCardIconShape(kind: item.icon)
                .stroke(
                    Palette.teal,
                    style: StrokeStyle(lineWidth: 1.15, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 14, height: 14)
                .frame(width: 16, height: 16)

            Text(item.name)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)

            Spacer(minLength: 4)

            Text(item.amount)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.teal)
                .lineLimit(1)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .frame(width: 160)
        .background {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Palette.card)
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
                }
                .shadow(color: Color.black.opacity(0.4), radius: 10, x: 0, y: 8)
        }
    }

    // MARK: - Timeline & Dismissal

    private func startSequence() {
        if reduceMotion || mode != .cold {
            dismissImmediately()
            return
        }

        timelineTask?.cancel()
        resetState()

        timelineTask = Task { @MainActor in
            // 0.0s: idle grey mic already on screen (no entrance fade).
            // 1.0s: mic + circle → teal, ripples begin.
            guard await sleepMilliseconds(1000) else { return }
            rippleStartDate = Date()
            withAnimation(Self.easeCurve(0.90)) {
                micActive = true
            }

            // 1.4s – 1.6s: folder base layers stagger in beneath stack.
            guard await sleepMilliseconds(400) else { return }
            withAnimation(Self.easeCurve(0.65)) {
                baseShown[0] = true
            }
            guard await sleepMilliseconds(100) else { return }
            withAnimation(Self.easeCurve(0.65)) {
                baseShown[1] = true
            }
            guard await sleepMilliseconds(100) else { return }
            withAnimation(Self.easeCurve(0.65)) {
                baseShown[2] = true
            }

            // 1.8s: "кофе 12 Br" + card 0
            guard await sleepMilliseconds(200) else { return }
            withAnimation(Self.easeCurve(0.55)) {
                chunkShown[0] = true
            }
            withAnimation(Self.cardDropCurve(0.72)) {
                cardShown[0] = true
            }

            // 2.8s: ", такси 890 ₽" + card 1
            guard await sleepMilliseconds(1000) else { return }
            withAnimation(Self.easeCurve(0.55)) {
                chunkShown[1] = true
            }
            withAnimation(Self.cardDropCurve(0.72)) {
                cardShown[1] = true
            }

            // 3.8s: ", обед 18 €" + card 2
            guard await sleepMilliseconds(1000) else { return }
            withAnimation(Self.easeCurve(0.55)) {
                chunkShown[2] = true
            }
            withAnimation(Self.cardDropCurve(0.72)) {
                cardShown[2] = true
            }

            // 5.2s: mic dims back to grey; speech line and stack disappear.
            guard await sleepMilliseconds(1400) else { return }
            withAnimation(Self.easeCurve(0.90)) {
                micDone = true
            }
            withAnimation(Self.easeCurve(0.55)) {
                speechHidden = true
                stackHidden = true
            }

            // 5.45s: checkmark enters with gentle overshoot (60% → 100% over 0.8s).
            guard await sleepMilliseconds(250) else { return }
            withAnimation(Self.easeCurve(0.48)) {
                checkVisible = true
                checkOvershoot = true
            }
            guard await sleepMilliseconds(480) else { return }
            ripplesStopped = true
            withAnimation(Self.easeCurve(0.32)) {
                checkOvershoot = false
            }

            // ~6.7s: smooth dissolve into Home (~7.05s total).
            guard await sleepMilliseconds(770) else { return }
            isDismissing = true
            withAnimation(Self.easeCurve(0.35)) {
                overlayOpacity = 0
            }
            try? await Task.sleep(for: .milliseconds(350))
            completeOnce()
        }
    }

    private func resetState() {
        micActive = false
        micDone = false
        rippleStartDate = nil
        ripplesStopped = false
        baseShown = [false, false, false]
        chunkShown = [false, false, false]
        cardShown = [false, false, false]
        speechHidden = false
        stackHidden = false
        checkVisible = false
        checkOvershoot = false
        overlayOpacity = 1
        isDismissing = false
        hasFinished = false
    }

    private func skipToHome() {
        guard !hasFinished, !isDismissing else { return }
        isDismissing = true
        ripplesStopped = true
        timelineTask?.cancel()
        timelineTask = nil

        if reduceMotion {
            completeOnce()
            return
        }

        withAnimation(.easeOut(duration: 0.18)) {
            overlayOpacity = 0
        }
        timelineTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            completeOnce()
        }
    }

    private func dismissImmediately() {
        timelineTask?.cancel()
        timelineTask = nil
        isDismissing = true
        ripplesStopped = true
        overlayOpacity = 0
        completeOnce()
    }

    private func completeOnce() {
        guard !hasFinished else { return }
        hasFinished = true
        onFinished()
    }

    private func sleepMilliseconds(_ ms: Int) async -> Bool {
        do {
            try await Task.sleep(for: .milliseconds(ms))
            return !Task.isCancelled && !isDismissing && !hasFinished
        } catch {
            return false
        }
    }

    // MARK: - Curves & Ripples

    private static func easeCurve(_ duration: TimeInterval) -> Animation {
        .timingCurve(0.22, 1.0, 0.36, 1.0, duration: duration)
    }

    private static func cardDropCurve(_ duration: TimeInterval) -> Animation {
        .timingCurve(0.33, 1.0, 0.68, 1.0, duration: duration)
    }

    private func rippleState(at date: Date, ringIndex: Int) -> (scale: CGFloat, opacity: Double) {
        guard let start = rippleStartDate else { return (1, 0) }
        let period = 2.6
        let delay = Double(ringIndex) * 0.65
        let elapsed = date.timeIntervalSince(start) - delay
        guard elapsed >= 0 else { return (1, 0) }

        let progress = elapsed.truncatingRemainder(dividingBy: period) / period
        let scaleEase = Self.cubicBezierY(for: progress, p1x: 0.22, p1y: 0.61, p2x: 0.36, p2y: 1.0)
        let scale = 1.0 + 0.5 * scaleEase

        let opacity: Double
        if progress < 0.18 {
            let local = progress / 0.18
            opacity = 0.30 * Self.cubicBezierY(for: local, p1x: 0.22, p1y: 0.61, p2x: 0.36, p2y: 1.0)
        } else {
            let local = (progress - 0.18) / 0.82
            opacity = 0.30 * (1.0 - Self.cubicBezierY(for: local, p1x: 0.22, p1y: 0.61, p2x: 0.36, p2y: 1.0))
        }
        return (CGFloat(scale), max(0, min(0.30, opacity)))
    }

    private static func cubicBezierY(
        for x: Double,
        p1x: Double,
        p1y: Double,
        p2x: Double,
        p2y: Double
    ) -> Double {
        let clampedX = max(0, min(1, x))
        var u = clampedX
        for _ in 0..<6 {
            let oneMinusU = 1 - u
            let bx = 3 * oneMinusU * oneMinusU * u * p1x
                + 3 * oneMinusU * u * u * p2x
                + u * u * u
            let dx = 3 * oneMinusU * oneMinusU * p1x
                + 6 * oneMinusU * u * (p2x - p1x)
                + 3 * u * u * (1 - p2x)
            if abs(dx) < 1e-6 { break }
            u = max(0, min(1, u - (bx - clampedX) / dx))
        }
        let oneMinusU = 1 - u
        return 3 * oneMinusU * oneMinusU * u * p1y
            + 3 * oneMinusU * u * u * p2y
            + u * u * u
    }
}

// MARK: - Vector Artwork (matching preview.html)

private struct StudioMicIcon: View {
    var color: Color
    var glowing: Bool

    var body: some View {
        ZStack {
            StudioMicBodyShape()
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round)
                )
            StudioMicGrilleShape()
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round)
                )
        }
        .shadow(color: glowing ? Color(hex: "5EC4C4").opacity(0.4) : .clear, radius: 2)
    }
}

/// Studio mic capsule, U-cradle, stem, and stand base (viewBox 54×72).
private struct StudioMicBodyShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 54
        let sy = rect.height / 72
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        var p = Path()
        // Capsule: x=15 y=4 w=24 h=36 rx=12 ry=12
        p.addRoundedRect(
            in: CGRect(x: rect.minX + 15 * sx, y: rect.minY + 4 * sy, width: 24 * sx, height: 36 * sy),
            cornerSize: CGSize(width: 12 * sx, height: 12 * sy)
        )
        // U-cradle: M12 22 v10 c0 8.5 6.7 14 15 14 s15 -5.5 15 -14 V22
        p.move(to: pt(12, 22))
        p.addLine(to: pt(12, 32))
        p.addCurve(to: pt(27, 46), control1: pt(12, 40.5), control2: pt(18.7, 46))
        p.addCurve(to: pt(42, 32), control1: pt(35.3, 46), control2: pt(42, 40.5))
        p.addLine(to: pt(42, 22))
        // Stem + stand base
        p.move(to: pt(27, 46))
        p.addLine(to: pt(27, 64))
        p.move(to: pt(17, 64))
        p.addLine(to: pt(37, 64))
        return p
    }
}

/// Three horizontal studio-mic grille ribs (viewBox 54×72).
private struct StudioMicGrilleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 54
        let sy = rect.height / 72
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        var p = Path()
        for y in [CGFloat(14), 21, 28] {
            p.move(to: pt(20, y))
            p.addLine(to: pt(34, y))
        }
        return p
    }
}

/// Completion checkmark (viewBox 24×24: M4 12.5 l5.5 5.5 L20 6).
private struct SplashCheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24
        let sy = rect.height / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        var p = Path()
        p.move(to: pt(4, 12.5))
        p.addLine(to: pt(9.5, 18))
        p.addLine(to: pt(20, 6))
        return p
    }
}

/// Compact 24×24 line icons matching the 3 cards in preview.html.
private struct SplashCardIconShape: Shape {
    enum Kind {
        case coffee
        case taxi
        case lunch
    }

    let kind: Kind

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24
        let sy = rect.height / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        var p = Path()
        switch kind {
        case .coffee:
            // Cup body with r=4 bottom corners
            p.move(to: pt(5, 9))
            p.addLine(to: pt(16, 9))
            p.addLine(to: pt(16, 14))
            p.addCurve(to: pt(12, 18), control1: pt(16, 16.209), control2: pt(14.209, 18))
            p.addLine(to: pt(9, 18))
            p.addCurve(to: pt(5, 14), control1: pt(6.791, 18), control2: pt(5, 16.209))
            p.closeSubpath()
            // Handle: M16 10 h1.5 a2.2 2.2 0 0 1 0 4.4 H16
            p.move(to: pt(16, 10))
            p.addLine(to: pt(17.5, 10))
            p.addCurve(to: pt(19.7, 12.2), control1: pt(18.715, 10), control2: pt(19.7, 10.985))
            p.addCurve(to: pt(17.5, 14.4), control1: pt(19.7, 13.415), control2: pt(18.715, 14.4))
            p.addLine(to: pt(16, 14.4))
            // Steam wisps
            p.move(to: pt(8, 4))
            p.addCurve(to: pt(8.5, 6), control1: pt(8, 5), control2: pt(8.5, 6))
            p.move(to: pt(12, 4))
            p.addCurve(to: pt(12.5, 6), control1: pt(12, 5), control2: pt(12.5, 6))

        case .taxi:
            // Roof
            p.move(to: pt(4, 13))
            p.addLine(to: pt(6, 8))
            p.addLine(to: pt(18, 8))
            p.addLine(to: pt(20, 13))
            // Body
            p.addRect(CGRect(x: rect.minX + 4 * sx, y: rect.minY + 13 * sy, width: 16 * sx, height: 4 * sy))
            // Wheels
            p.addEllipse(in: CGRect(
                x: rect.minX + (7.5 - 1.4) * sx,
                y: rect.minY + (17 - 1.4) * sy,
                width: 2.8 * sx,
                height: 2.8 * sy
            ))
            p.addEllipse(in: CGRect(
                x: rect.minX + (16.5 - 1.4) * sx,
                y: rect.minY + (17 - 1.4) * sy,
                width: 2.8 * sx,
                height: 2.8 * sy
            ))

        case .lunch:
            // Fork tines + handle
            p.move(to: pt(7, 3))
            p.addLine(to: pt(7, 11))
            p.move(to: pt(10, 3))
            p.addLine(to: pt(10, 11))
            p.move(to: pt(7, 11))
            p.addLine(to: pt(10, 11))
            p.addLine(to: pt(10, 21))
            // Knife
            p.move(to: pt(14, 3))
            p.addCurve(to: pt(14, 10), control1: pt(16, 5), control2: pt(16, 8))
            p.addLine(to: pt(14, 21))
        }
        return p
    }
}

/// Environment flag so Home can run a one-shot balance / mic pulse.
private struct LaunchHomePulseKey: EnvironmentKey {
    static let defaultValue: Int = 0
}

extension EnvironmentValues {
    var launchHomePulseToken: Int {
        get { self[LaunchHomePulseKey.self] }
        set { self[LaunchHomePulseKey.self] = newValue }
    }
}

/// Interpolates currency text for count-up hero reveals.
struct AnimatedCurrencyLabel: View, Animatable {
    var amount: Double
    var code: AppCurrency

    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    var body: some View {
        Text(MoneyFormat.currency(amount, code: code))
    }
}

#Preview {
    LaunchWowOverlay(mode: .cold, onFinished: {})
}
