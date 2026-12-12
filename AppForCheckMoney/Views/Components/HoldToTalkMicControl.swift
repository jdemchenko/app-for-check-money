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
            if session.showLockHint {
                lockHint
                    .offset(y: compact ? -72 : -88)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            if session.isLocked {
                cancelTrash
                    .offset(x: compact ? -78 : -96)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))

                stopButton
                    .offset(x: compact ? 78 : 96)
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
                    // Locked: primary mic tap still stops (Stop capsule is the obvious affordance).
                    guard !disabled, session.isLocked else { return }
                    emitStop()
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
                .accessibilityAction(named: L10n.string("voice.lockRecording")) {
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
            return L10n.string("voice.lockRecording")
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
        let pull = session.isLocked ? 1.0 : Double(session.lockProgress)
        return VStack(spacing: 6) {
            Image(systemName: session.isLocked ? "lock.fill" : "lock.open")
                .font(.system(size: compact ? 16 : 18, weight: .semibold))
                .foregroundStyle(session.isLocked ? AppTheme.accent : Color.secondary)
                .scaleEffect(reduceMotion ? 1 : (0.92 + 0.08 * pull))
                .offset(y: reduceMotion || session.isLocked ? 0 : (1 - session.lockProgress) * 10)

            if !session.isLocked {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.secondary.opacity(0.9))
                    .opacity(0.45 + 0.55 * pull)
                    .offset(y: reduceMotion ? 0 : (1 - session.lockProgress) * 8)

                Text(L10n.string("voice.lockHint"))
                    .font(AppTheme.TypeScale.caption2.weight(.medium))
                    .foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: compact ? 148 : 168)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: AppTheme.borderWidth)
                }
        }
        .opacity(session.isLocked ? 1 : Double(min(1, max(0.72, 0.72 + 0.28 * session.lockProgress))))
        .accessibilityHidden(true)
    }

    private var stopButton: some View {
        Button(action: emitStop) {
            Text(L10n.string("voice.stop"))
                .font(.system(size: compact ? 13 : 14, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .padding(.horizontal, compact ? 12 : 14)
                .frame(minHeight: 44)
                .background {
                    Capsule(style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(AppTheme.accent.opacity(0.28), lineWidth: AppTheme.borderWidth)
                        }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.string("voice.stop"))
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
                // If we went to background mid-drag, phase may already be idle — no-op.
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
            emitStop()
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

    private func emitStop() {
        guard !disabled else { return }
        if let event = session.requestStop() {
            onEvent(event)
        }
    }

    private func emitCancel() {
        guard !disabled else { return }
        if let event = session.requestCancel() {
            onEvent(event)
        }
    }
}
