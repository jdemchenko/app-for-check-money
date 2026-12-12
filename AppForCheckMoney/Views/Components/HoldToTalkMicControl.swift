import SwiftUI

/// Quiet Telegram-style hold / lock / cancel chrome around a mic glyph.
/// Callers own `SpeechRecognizer`; this view only reports session events.
/// While holding: trash hint on the leading side, lock target on the trailing side.
/// While locked: trash cancels; primary glyph (stop) finishes — no separate Stop capsule.
struct HoldToTalkMicControl<Glyph: View>: View {
    @Binding var session: MicHoldSession
    var disabled: Bool = false
    var listening: Bool = false
    var pulse: Bool = false
    var compact: Bool = false
    var onEvent: (MicHoldSession.Event) -> Void
    @ViewBuilder var glyph: () -> Glyph

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        ZStack {
            if session.isLocked {
                cancelTrash
                    .offset(x: leadingOffset)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))

                lockAffordance(locked: true)
                    .offset(x: trailingOffset)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            } else if session.isHolding {
                if session.cancelProgress > 0.15 {
                    cancelHint
                        .offset(x: leadingOffset)
                        .opacity(Double(min(1, session.cancelProgress)))
                }

                lockAffordance(locked: false)
                    .offset(x: trailingOffset)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            glyph()
                .scaleEffect(scale)
                .opacity(disabled ? 0.55 : 1)
                // Generous hit target so the first finger-down is not missed near the rim.
                .frame(minWidth: compact ? 72 : 88, minHeight: compact ? 72 : 88)
                .contentShape(Circle())
                // Beat ScrollView / tab chrome so hold starts on the first touch.
                .highPriorityGesture(session.isLocked ? nil : holdGesture)
                .onTapGesture {
                    // Locked: primary mic (stop glyph) finishes the utterance.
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
        // If mic becomes unavailable / permission mid-hold, still finish the session on finger-up.
        .onChange(of: disabled) { _, isDisabled in
            guard isDisabled, session.isHolding else { return }
            if let event = session.touchEnded() {
                onEvent(event)
            }
        }
    }

    private var sideOffset: CGFloat { compact ? 78 : 96 }

    /// Leading side (cancel / trash) — RTL-aware.
    private var leadingOffset: CGFloat {
        layoutDirection == .rightToLeft ? sideOffset : -sideOffset
    }

    /// Trailing side (lock target) — RTL-aware.
    private var trailingOffset: CGFloat {
        layoutDirection == .rightToLeft ? -sideOffset : sideOffset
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

    @ViewBuilder
    private func lockAffordance(locked: Bool) -> some View {
        let pull = locked ? 1.0 : Double(session.lockProgress)
        VStack(spacing: 4) {
            Image(systemName: locked ? "lock.fill" : "lock.open")
                .font(compact ? AppTheme.TypeScale.callout.weight(.semibold) : AppTheme.TypeScale.body.weight(.semibold))
                .foregroundStyle(locked || session.lockProgress >= 1 ? AppTheme.accent : Color.secondary)
                .scaleEffect(reduceMotion ? 1 : (0.92 + 0.08 * pull))
                .frame(width: AppTheme.touchMin, height: AppTheme.touchMin)
                .background {
                    Circle()
                        .fill(AppTheme.chromeControlFill(colorScheme))
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    (locked ? AppTheme.accent : Color.primary).opacity(locked ? 0.28 : 0.08),
                                    lineWidth: AppTheme.borderWidth
                                )
                        }
                }
                .offset(x: reduceMotion || locked ? 0 : (1 - session.lockProgress) * -6)

            if !locked {
                L10n.text("voice.lockHint")
                    .font(AppTheme.TypeScale.caption2.weight(.medium))
                    .foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: compact ? 88 : 100)
                    .opacity(0.55 + 0.45 * pull)
            }
        }
        .opacity(locked ? 1 : Double(min(1, max(0.78, 0.78 + 0.22 * session.lockProgress))))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var cancelTrash: some View {
        Button(action: emitCancel) {
            Image(systemName: "trash.fill")
                .font(compact ? AppTheme.TypeScale.callout.weight(.semibold) : AppTheme.TypeScale.body.weight(.semibold))
                .foregroundStyle(AppTheme.expense)
                .frame(width: AppTheme.touchMin, height: AppTheme.touchMin)
                .background {
                    Circle()
                        .fill(AppTheme.chromeControlFill(colorScheme))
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
            .font(AppTheme.TypeScale.callout.weight(.medium))
            .foregroundStyle(AppTheme.expense)
            .frame(width: AppTheme.touchMin, height: AppTheme.touchMin)
            .background {
                Circle()
                    .fill(AppTheme.chromeControlFill(colorScheme).opacity(0.92))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var holdGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard !disabled else { return }
                if session.isIdle {
                    // Instant tactile + visual feedback before the (heavier) speech.start().
                    Haptics.micDown()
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
                // Always allow finger-up to complete / cancel even if `disabled` flipped mid-hold
                // (unavailable / requestingPermission used to freeze .holding forever).
                guard session.isHolding else { return }
                if let event = session.touchEnded() {
                    onEvent(event)
                }
            }
    }

    private func directedTranslation(_ raw: CGSize) -> CGSize {
        // Cancel → leading; lock → trailing (RTL-aware).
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
                translation: CGSize(width: MicHoldSession.lockThreshold, height: 0)
            ) {
                session = copy
                onEvent(event)
            }
        }
    }

    private func emitStop() {
        // Allow stop/cancel while active even if the mic became disabled mid-session.
        guard !disabled || session.isActive else { return }
        if let event = session.requestStop() {
            onEvent(event)
        }
    }

    private func emitCancel() {
        guard !disabled || session.isActive else { return }
        if let event = session.requestCancel() {
            onEvent(event)
        }
    }
}
