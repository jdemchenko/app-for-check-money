import SwiftUI

/// First-install "Mic + cards" splash intro → Home (gated by LaunchWowStore / UserDefaults).
/// Spec: black canvas, brand teal (AppTheme.accent / #539999), studio mic + ripples, 8 expense cards
/// alternatingly pulled into the mic, ending with checkmark (~6.8s) → Home.
/// Tap anywhere skips immediately to Home. Reduce Motion → instant Home.
struct LaunchWowOverlay: View {
    var mode: LaunchWowStore.Phase
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var micVisible = false
    @State private var micActive = false
    @State private var rippleStartDate: Date?
    @State private var ripplesStopped = false
    @State private var cardPhases: [CardPhase] = Array(repeating: .hidden, count: 8)
    @State private var checkVisible = false
    @State private var checkOvershoot = false
    @State private var overlayOpacity: Double = 1
    @State private var isDismissing = false
    @State private var hasFinished = false
    @State private var timelineTask: Task<Void, Never>?
    /// Invalidates in-flight timeline work after cancel/restart so a cancelled task
    /// cannot call `onFinished` for a newer sequence (or leave the store in `.cold`).
    @State private var sequenceID = UUID()

    private enum CardPhase {
        case hidden
        case visible
        case sucked
    }

    private enum Palette {
        static let background = Color.black
        static let teal = AppTheme.accent
        static let micIdle = Color(hex: "6E6E73")
        static let card = Color(hex: "1C1C1E")
        static let text = Color(hex: "F2F2F2")
        static let muted = Color(hex: "8E8E93")
    }

    private struct SplashCardItem {
        let icon: SplashCardIconShape.Kind
        let amountKey: String
        let titleKey: String
        let ox: CGFloat
        let oy: CGFloat
    }

    private static let cards: [SplashCardItem] = [
        SplashCardItem(icon: .coffee, amountKey: "splash.card.coffee.amount", titleKey: "splash.card.coffee.title", ox: -102, oy: -118),
        SplashCardItem(icon: .car, amountKey: "splash.card.taxi.amount", titleKey: "splash.card.taxi.title", ox: -110, oy: -42),
        SplashCardItem(icon: .bag, amountKey: "splash.card.shopping.amount", titleKey: "splash.card.shopping.title", ox: -106, oy: 32),
        SplashCardItem(icon: .food, amountKey: "splash.card.food.amount", titleKey: "splash.card.food.title", ox: -98, oy: 106),
        SplashCardItem(icon: .music, amountKey: "splash.card.subscription.amount", titleKey: "splash.card.subscription.title", ox: 102, oy: -118),
        SplashCardItem(icon: .home, amountKey: "splash.card.housing.amount", titleKey: "splash.card.housing.title", ox: 110, oy: -42),
        SplashCardItem(icon: .cart, amountKey: "splash.card.groceries.amount", titleKey: "splash.card.groceries.title", ox: 106, oy: 32),
        SplashCardItem(icon: .chart, amountKey: "splash.card.investments.amount", titleKey: "splash.card.investments.title", ox: 98, oy: 106),
    ]

    /// Alternating L/R suction order matching preview.html.
    private static let suctionOrder: [Int] = [0, 4, 1, 5, 2, 6, 3, 7]

    private var checkScale: CGFloat {
        guard checkVisible else { return 0.4 }
        return checkOvershoot ? 1.08 : 1.0
    }

    private func cardScale(for phase: CardPhase) -> CGFloat {
        switch phase {
        case .hidden: return 0.92
        case .visible: return 1.0
        case .sucked: return 0.18
        }
    }

    var body: some View {
        ZStack {
            Palette.background
                .ignoresSafeArea()

            micCluster
                .zIndex(2)

            ForEach(Array(Self.cards.enumerated()), id: \.offset) { index, item in
                let phase = cardPhases[index]
                let offsetX: CGFloat = phase == .sucked ? item.ox * 0.08 : item.ox
                let offsetY: CGFloat = phase == .sucked ? item.oy * 0.08 : item.oy
                let rotation: Double = phase == .sucked ? (item.ox > 0 ? -18 : 18) : 0
                let opacity: Double = phase == .visible ? 1 : 0

                splashCard(item)
                    .rotationEffect(.degrees(rotation))
                    .scaleEffect(cardScale(for: phase))
                    .offset(x: offsetX, y: offsetY)
                    .opacity(opacity)
                    .zIndex(3)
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
            LaunchWowStore.shared.armColdWatchdog()
            startSequence()
        }
        .onDisappear {
            timelineTask?.cancel()
            timelineTask = nil
            // Critical: never leave LaunchWowStore.phase == .cold after teardown.
            // Appearance/layout churn can cancel the timeline without isDismissing.
            if !hasFinished {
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

    private var micCluster: some View {
        ZStack {
            ripplesLayer
                .opacity(micActive ? 1 : 0)
                .animation(Self.easeCurve(0.45), value: micActive)

            Circle()
                .stroke(Palette.teal, lineWidth: 3)
                .blur(radius: 9)
                .opacity(micActive ? 0.30 : 0)

            Circle()
                .stroke(micActive ? Palette.teal : Palette.micIdle, lineWidth: 1.5)
                .shadow(color: micActive ? Palette.teal.opacity(0.28) : .clear, radius: 11)

            StudioMicIcon(
                color: micActive ? Palette.teal : Palette.micIdle,
                glowing: micActive
            )
            .frame(width: 36, height: 48)
        }
        .frame(width: 88, height: 88)
        .overlay(alignment: .topTrailing) {
            SplashCheckmarkShape()
                .stroke(
                    Palette.teal,
                    style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 22, height: 22)
                .shadow(color: Palette.teal.opacity(0.45), radius: 4)
                .opacity(checkVisible ? 1 : 0)
                .scaleEffect(checkScale)
                .rotationEffect(.degrees(checkVisible ? 0 : -12))
                .offset(x: 4, y: -2)
        }
        .opacity(micVisible ? 1 : 0)
        .scaleEffect(micVisible ? 1 : 0.94)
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

    private func splashCard(_ item: SplashCardItem) -> some View {
        HStack(spacing: 6) {
            SplashCardIconShape(kind: item.icon)
                .stroke(
                    Palette.teal,
                    style: StrokeStyle(lineWidth: 1.15, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 14, height: 14)
                .frame(width: 16, height: 16)

            VStack(alignment: .leading, spacing: 1) {
                BynText(L10n.string(item.amountKey), size: 11, weight: .semibold)
                    .tracking(-0.22)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                L10n.verbatim(L10n.string(item.titleKey))
                    .font(.system(size: 9, weight: .regular))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 9)
        .frame(width: 104)
        .background {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Palette.card)
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
                }
                .shadow(color: Color.black.opacity(0.30), radius: 8, x: 0, y: 6)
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
        let id = UUID()
        sequenceID = id

        timelineTask = Task { @MainActor in
            // 0.1s: idle grey mic enters smoothly (1.0s ease-out).
            guard await sleepMilliseconds(100, sequenceID: id) else {
                finishIfCurrent(id)
                return
            }
            withAnimation(Self.easeCurve(1.0)) {
                micVisible = true
            }

            // 1.4s: mic + circle → brand teal, ripples begin.
            guard await sleepMilliseconds(1300, sequenceID: id) else {
                finishIfCurrent(id)
                return
            }
            rippleStartDate = Date()
            withAnimation(Self.easeCurve(1.0)) {
                micActive = true
            }

            // 2.2s+: 8 cards appear staggered 140ms apart (2.20s → 3.18s).
            guard await sleepMilliseconds(800, sequenceID: id) else {
                finishIfCurrent(id)
                return
            }
            for index in 0..<Self.cards.count {
                if index > 0 {
                    guard await sleepMilliseconds(140, sequenceID: id) else {
                        finishIfCurrent(id)
                        return
                    }
                }
                withAnimation(Self.easeOutCubic(0.70)) {
                    cardPhases[index] = .visible
                }
            }

            // 3.4s+: alternating L/R suction into mic every 400ms (3.40s → 6.20s).
            guard await sleepMilliseconds(220, sequenceID: id) else {
                finishIfCurrent(id)
                return
            }
            for (step, cardIndex) in Self.suctionOrder.enumerated() {
                if step > 0 {
                    guard await sleepMilliseconds(400, sequenceID: id) else {
                        finishIfCurrent(id)
                        return
                    }
                }
                withAnimation(Self.easeInOutCubic(0.78)) {
                    cardPhases[cardIndex] = .sucked
                }
            }

            // 6.8s: checkmark enters with gentle overshoot (60% → 100% over 0.85s).
            guard await sleepMilliseconds(600, sequenceID: id) else {
                finishIfCurrent(id)
                return
            }
            withAnimation(Self.easeCurve(0.51)) {
                checkVisible = true
                checkOvershoot = true
            }
            guard await sleepMilliseconds(510, sequenceID: id) else {
                finishIfCurrent(id)
                return
            }
            withAnimation(Self.easeCurve(0.34)) {
                checkOvershoot = false
            }

            // ~7.75s: smooth dissolve into Home (~8.1s total).
            guard await sleepMilliseconds(440, sequenceID: id) else {
                finishIfCurrent(id)
                return
            }
            guard sequenceID == id, !hasFinished else { return }
            isDismissing = true
            ripplesStopped = true
            withAnimation(Self.easeCurve(0.35)) {
                overlayOpacity = 0
            }
            try? await Task.sleep(for: .milliseconds(350))
            finishIfCurrent(id)
        }
    }

    private func resetState() {
        micVisible = false
        micActive = false
        rippleStartDate = nil
        ripplesStopped = false
        cardPhases = Array(repeating: .hidden, count: Self.cards.count)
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

    private func finishIfCurrent(_ id: UUID) {
        guard sequenceID == id else { return }
        completeOnce()
    }

    private func sleepMilliseconds(_ ms: Int, sequenceID id: UUID) async -> Bool {
        do {
            try await Task.sleep(for: .milliseconds(ms))
            return sequenceID == id && !Task.isCancelled && !isDismissing && !hasFinished
        } catch {
            return false
        }
    }

    // MARK: - Curves & Ripples

    private static func easeCurve(_ duration: TimeInterval) -> Animation {
        .timingCurve(0.22, 1.0, 0.36, 1.0, duration: duration)
    }

    private static func easeOutCubic(_ duration: TimeInterval) -> Animation {
        .timingCurve(0.33, 1.0, 0.68, 1.0, duration: duration)
    }

    private static func easeInOutCubic(_ duration: TimeInterval) -> Animation {
        .timingCurve(0.65, 0.0, 0.35, 1.0, duration: duration)
    }

    private func rippleState(at date: Date, ringIndex: Int) -> (scale: CGFloat, opacity: Double) {
        guard let start = rippleStartDate else { return (1, 0) }
        let period = 2.8
        let delay = Double(ringIndex) * 0.7
        let elapsed = date.timeIntervalSince(start) - delay
        guard elapsed >= 0 else { return (1, 0) }

        let progress = elapsed.truncatingRemainder(dividingBy: period) / period
        let scaleEase = Self.cubicBezierY(for: progress, p1x: 0.22, p1y: 0.61, p2x: 0.36, p2y: 1.0)
        let scale = 1.0 + 0.55 * scaleEase

        let opacity: Double
        if progress < 0.18 {
            let local = progress / 0.18
            opacity = 0.35 * Self.cubicBezierY(for: local, p1x: 0.22, p1y: 0.61, p2x: 0.36, p2y: 1.0)
        } else {
            let local = (progress - 0.18) / 0.82
            opacity = 0.35 * (1.0 - Self.cubicBezierY(for: local, p1x: 0.22, p1y: 0.61, p2x: 0.36, p2y: 1.0))
        }
        return (CGFloat(scale), max(0, min(0.35, opacity)))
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
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
                )
            StudioMicGrilleShape()
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round)
                )
        }
        .shadow(color: glowing ? AppTheme.accent.opacity(0.4) : .clear, radius: 2)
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
        p.addRoundedRect(
            in: CGRect(x: rect.minX + 15 * sx, y: rect.minY + 4 * sy, width: 24 * sx, height: 36 * sy),
            cornerSize: CGSize(width: 12 * sx, height: 12 * sy)
        )
        p.move(to: pt(12, 22))
        p.addLine(to: pt(12, 32))
        p.addCurve(to: pt(27, 46), control1: pt(12, 40.5), control2: pt(18.7, 46))
        p.addCurve(to: pt(42, 32), control1: pt(35.3, 46), control2: pt(42, 40.5))
        p.addLine(to: pt(42, 22))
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

/// Compact 24×24 line icons matching the 8 cards in preview.html.
private struct SplashCardIconShape: Shape {
    enum Kind {
        case coffee
        case car
        case bag
        case food
        case music
        case home
        case cart
        case chart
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
            // Cup body: M4 8 h12 v5 a4 4 0 0 1 -4 4 H8 a4 4 0 0 1 -4 -4 V8 z
            p.move(to: pt(4, 8))
            p.addLine(to: pt(16, 8))
            p.addLine(to: pt(16, 13))
            p.addCurve(to: pt(12, 17), control1: pt(16, 15.209), control2: pt(14.209, 17))
            p.addLine(to: pt(8, 17))
            p.addCurve(to: pt(4, 13), control1: pt(5.791, 17), control2: pt(4, 15.209))
            p.closeSubpath()
            // Handle: M16 9 h2 a2.5 2.5 0 0 1 0 5 h-2
            p.move(to: pt(16, 9))
            p.addLine(to: pt(18, 9))
            p.addCurve(to: pt(20.5, 11.5), control1: pt(19.381, 9), control2: pt(20.5, 10.119))
            p.addCurve(to: pt(18, 14), control1: pt(20.5, 12.881), control2: pt(19.381, 14))
            p.addLine(to: pt(16, 14))
            // Steam: M8 3 v2 M12 3 v2
            p.move(to: pt(8, 3))
            p.addLine(to: pt(8, 5))
            p.move(to: pt(12, 3))
            p.addLine(to: pt(12, 5))

        case .car:
            // Roof + body + wheels
            p.move(to: pt(3, 13))
            p.addLine(to: pt(5, 8))
            p.addLine(to: pt(19, 8))
            p.addLine(to: pt(21, 13))
            p.addRect(CGRect(x: rect.minX + 3 * sx, y: rect.minY + 13 * sy, width: 18 * sx, height: 4 * sy))
            p.addEllipse(in: CGRect(
                x: rect.minX + 6 * sx,
                y: rect.minY + 15.5 * sy,
                width: 3 * sx,
                height: 3 * sy
            ))
            p.addEllipse(in: CGRect(
                x: rect.minX + 15 * sx,
                y: rect.minY + 15.5 * sy,
                width: 3 * sx,
                height: 3 * sy
            ))

        case .bag:
            // Bag body: M6 8 h12 l-1 12 H7 L6 8 z
            p.move(to: pt(6, 8))
            p.addLine(to: pt(18, 8))
            p.addLine(to: pt(17, 20))
            p.addLine(to: pt(7, 20))
            p.closeSubpath()
            // Handle: M9 8 a3 3 0 0 1 6 0
            p.move(to: pt(9, 8))
            p.addCurve(to: pt(12, 5), control1: pt(9, 6.343), control2: pt(10.343, 5))
            p.addCurve(to: pt(15, 8), control1: pt(13.657, 5), control2: pt(15, 6.343))

        case .food:
            // Bowl: M4 11 h16 v2 a6 6 0 0 1 -6 6 h-4 a6 6 0 0 1 -6 -6 v-2 z
            p.move(to: pt(4, 11))
            p.addLine(to: pt(20, 11))
            p.addLine(to: pt(20, 13))
            p.addCurve(to: pt(14, 19), control1: pt(20, 16.314), control2: pt(17.314, 19))
            p.addLine(to: pt(10, 19))
            p.addCurve(to: pt(4, 13), control1: pt(6.686, 19), control2: pt(4, 16.314))
            p.closeSubpath()
            // Dome: M8 11 V8 a4 4 0 0 1 8 0 v3
            p.move(to: pt(8, 11))
            p.addLine(to: pt(8, 8))
            p.addCurve(to: pt(12, 4), control1: pt(8, 5.791), control2: pt(9.791, 4))
            p.addCurve(to: pt(16, 8), control1: pt(14.209, 4), control2: pt(16, 5.791))
            p.addLine(to: pt(16, 11))

        case .music:
            // Beam + stems + note heads
            p.move(to: pt(9, 18))
            p.addLine(to: pt(9, 6))
            p.addLine(to: pt(19, 4))
            p.addLine(to: pt(19, 16))
            p.addEllipse(in: CGRect(
                x: rect.minX + 4.5 * sx,
                y: rect.minY + 15.5 * sy,
                width: 5 * sx,
                height: 5 * sy
            ))
            p.addEllipse(in: CGRect(
                x: rect.minX + 14.5 * sx,
                y: rect.minY + 13.5 * sy,
                width: 5 * sx,
                height: 5 * sy
            ))

        case .home:
            // Roof + walls
            p.move(to: pt(3, 11))
            p.addLine(to: pt(12, 4))
            p.addLine(to: pt(21, 11))
            p.move(to: pt(5, 10))
            p.addLine(to: pt(5, 19))
            p.addLine(to: pt(19, 19))
            p.addLine(to: pt(19, 10))

        case .cart:
            // Basket + handle + wheels
            p.move(to: pt(3, 4))
            p.addLine(to: pt(5, 4))
            p.addLine(to: pt(7.5, 15))
            p.addLine(to: pt(17.5, 15))
            p.addLine(to: pt(19.5, 8))
            p.addLine(to: pt(7, 8))
            p.addEllipse(in: CGRect(
                x: rect.minX + 7.5 * sx,
                y: rect.minY + 17.5 * sy,
                width: 3 * sx,
                height: 3 * sy
            ))
            p.addEllipse(in: CGRect(
                x: rect.minX + 14.5 * sx,
                y: rect.minY + 17.5 * sy,
                width: 3 * sx,
                height: 3 * sy
            ))

        case .chart:
            // Axes + 3 bars
            p.move(to: pt(4, 19))
            p.addLine(to: pt(4, 5))
            p.move(to: pt(4, 19))
            p.addLine(to: pt(20, 19))
            p.move(to: pt(8, 15))
            p.addLine(to: pt(8, 12))
            p.move(to: pt(12, 15))
            p.addLine(to: pt(12, 8))
            p.move(to: pt(16, 15))
            p.addLine(to: pt(16, 9))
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
    /// Point size for the amount (do not wrap with `.font` — that drops the U+E000 run).
    var size: CGFloat = 48
    var weight: Font.Weight = .semibold
    var design: Font.Design = .rounded
    /// When false the label jumps straight to the target, so `.numericText` can roll the digits.
    var countsUp: Bool = true

    var animatableData: Double {
        get { amount }
        set {
            if countsUp { amount = newValue }
        }
    }

    var body: some View {
        BynText(
            MoneyFormat.currency(amount, code: code),
            size: size,
            weight: weight,
            design: design,
            monospacedDigit: true
        )
    }
}

#Preview {
    LaunchWowOverlay(mode: .cold, onFinished: {})
}
