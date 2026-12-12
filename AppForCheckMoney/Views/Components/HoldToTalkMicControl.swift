import SwiftUI

/// Quiet Telegram-style hold / lock / cancel chrome around a mic glyph.
/// Callers own `SpeechRecognizer`; this view only reports session events.
struct HoldToTalkMicControl<Glyph: View>: View {
    @Binding var session: MicHoldSession
    var disabled: Bool = false
    var listening: Bool = false
    var pulse: Bool = false
    var compact: Bool = false
    var onEvent: (MicHoldSession.Event) -> Void
    @ViewBuilder var glyph: () -> Glyph

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        ZStack {
            if session.showLockHint || session.isLocked {
                lockHint
                    .offset(y: compact ? -64 : -78)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            if session.isLocked {
                cancelTrash
                    .offset(x: compact ? -78 : -96)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            } else if session.isHolding, session.cancelProgress > 0.15 {
                cancelHint
                    .offset(x: compact ? -78 : -96)
                    .opacity(Double(min(1, session.cancelProgress)))
            }

            glyph()
                .scaleEffect(scale)
                .opacity(disabled ? 0.55 : 1)
                .contentShape(Circle())
                .gesture(session.isLocked ? nil : holdGesture)
                .onTapGesture {
                    guard !disabled, session.isLocked else { return }
                    if let event = session.requestStop() {
                        onEvent(event)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityHint(accessibilityHint)
                .accessibilityAddTraits(.isButton)
                .accessibilityAddTraits(.startsMediaSession)
                .accessibilityInputLabels([
                    L10n.string("a11y.mic.label"),
                    L10n.string("a11y.voice.mic"),
                    accessibilityLabel,
                ])
                .accessibilityAction { handleAccessibilityActivate() }
                .accessibilityAction(.magicTap) { handleAccessibilityActivate() }
                .accessibilityAction(named: L10n.string("voice.lock")) {
                    lockFromAccessibility()
                }
                .accessibilityAction(named: L10n.string("common.cancel")) {
                    emitCancel()
                }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : AppTheme.springSnappy, value: session.phase)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : AppTheme.springSnappy, value: session.lockProgress)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : AppTheme.springSnappy, value: session.cancelProgress)
    }

    private var scale: CGFloat {
        if reduceMotion { return 1.0 }
        if session.isHolding || session.isLocked || listening || pulse { return 1.05 }
        return 1.0
    }

    private var accessibilityLabel: String {
        switch session.phase {
        case .idle:
            return L10n.string("voice.start")
        case .holding:
            return L10n.string("voice.lock")
        case .locked:
            return L10n.string("voice.stop")
        }
    }

    private var accessibilityHint: String {
        switch session.phase {
        case .idle:
            return L10n.string("a11y.mic.hint") + " " + L10n.string("a11y.feature.holdMic")
        case .holding:
            return L10n.string("a11y.mic.hintLock")
        case .locked:
            return L10n.string("a11y.mic.hintStop")
        }
    }

    private var lockHint: some View {
        VStack(spacing: 4) {
            Image(systemName: session.isLocked ? "lock.fill" : "lock.open")
                .font(.system(size: compact ? 16 : 18, weight: .semibold))
                .foregroundStyle(session.isLocked ? AppTheme.accent : Color.secondary)
            if !session.isLocked {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.secondary.opacity(0.85))
                    .opacity(0.55 + 0.45 * Double(session.lockProgress))
                    .offset(y: reduceMotion ? 0 : (1 - session.lockProgress) * 6)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: AppTheme.borderWidth)
                }
        }
        .opacity(session.isLocked ? 1 : Double(min(1, max(0.35, session.lockProgress))))
        .accessibilityHidden(true)
    }

    private var cancelTrash: some View {
        Button(action: emitCancel) {
            Image(systemName: "trash.fill")
                .font(.system(size: compact ? 16 : 18, weight: .semibold))
                .foregroundStyle(AppTheme.expense)
                .frame(width: 44, height: 44)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay {
                            Circle()
                                .strokeBorder(AppTheme.expense.opacity(0.28), lineWidth: AppTheme.borderWidth)
                        }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.string("common.cancel"))
    }

    private var cancelHint: some View {
        Image(systemName: "trash")
            .font(.system(size: compact ? 15 : 17, weight: .medium))
            .foregroundStyle(AppTheme.expense)
            .frame(width: 40, height: 40)
            .background {
                Circle()
                    .fill(.ultraThinMaterial.opacity(0.85))
            }
            .accessibilityHidden(true)
    }

    private var holdGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard !disabled else { return }
                if session.isIdle {
                    if let event = session.touchBegan() {
                        onEvent(event)
                    }
                }
                guard session.isHolding else { return }
                let translation = directedTranslation(value.translation)
                if let event = session.touchMoved(translation: translation) {
                    onEvent(event)
                }
            }
            .onEnded { _ in
                guard !disabled else { return }
                guard session.isHolding else { return }
                if let event = session.touchEnded() {
                    onEvent(event)
                }
            }
    }

    private func directedTranslation(_ raw: CGSize) -> CGSize {
        // Cancel always slides toward the leading edge (RTL-aware).
        let x = layoutDirection == .rightToLeft ? -raw.width : raw.width
        return CGSize(width: x, height: raw.height)
    }

    /// VoiceOver cannot hold: activate starts locked free dictation; activate again stops.
    private func handleAccessibilityActivate() {
        guard !disabled else { return }
        switch session.phase {
        case .idle:
            if let event = session.beginLocked() {
                onEvent(event)
            }
        case .holding, .locked:
            if let event = session.requestStop() {
                onEvent(event)
            }
        }
    }

    private func lockFromAccessibility() {
        guard !disabled else { return }
        if session.isIdle {
            if let event = session.beginLocked() {
                onEvent(event)
            }
            return
        }
        if session.isHolding {
            var copy = session
            if let event = copy.touchMoved(
                translation: CGSize(width: 0, height: -MicHoldSession.lockThreshold)
            ) {
                session = copy
                onEvent(event)
            }
        }
    }

    private func emitCancel() {
        guard !disabled else { return }
        if let event = session.requestCancel() {
            onEvent(event)
        }
    }
}
