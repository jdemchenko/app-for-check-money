import SwiftUI

enum QuietMilestoneKind: String, Equatable {
    case limitHeld
    case goalAchieved
    case firstWeek

    var symbolName: String {
        switch self {
        case .limitHeld: return "checkmark.shield"
        case .goalAchieved: return "flag.checkered"
        case .firstWeek: return "calendar.badge.checkmark"
        }
    }

    var a11yKey: String {
        switch self {
        case .limitHeld: return "a11y.milestone.limitHeld"
        case .goalAchieved: return "a11y.milestone.goalAchieved"
        case .firstWeek: return "a11y.milestone.firstWeek"
        }
    }
}

/// Soft top toast for quiet milestones - separate from limit warnings.
@MainActor
final class QuietMilestonePresenter: ObservableObject {
    static let shared = QuietMilestonePresenter()

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let kind: QuietMilestoneKind
        let title: String
        let body: String
    }

    @Published private(set) var current: Item?

    private var queue: [Item] = []
    private var dismissTask: Task<Void, Never>?

    func present(kind: QuietMilestoneKind, title: String, body: String) {
        let item = Item(kind: kind, title: title, body: body)
        if current == nil {
            show(item)
        } else {
            queue.append(item)
        }
    }

    func dismissCurrent() {
        dismissTask?.cancel()
        dismissTask = nil
        withAnimation(AppTheme.springSoft) {
            current = nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.dequeueNext()
        }
    }

    private func show(_ item: Item) {
        withAnimation(AppTheme.springSoft) {
            current = item
        }
        Haptics.soft()
        announce(item)
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, current?.id == item.id else { return }
            dismissCurrent()
        }
    }

    private func dequeueNext() {
        guard current == nil, !queue.isEmpty else { return }
        show(queue.removeFirst())
    }

    private func announce(_ item: Item) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        let text = CurrencyAmountFormat.plainifying(
            L10n.string(item.kind.a11yKey) + ". " + item.title + ". " + item.body
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }
}

struct QuietMilestoneOverlay: View {
    @ObservedObject private var presenter = QuietMilestonePresenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    @State private var appeared = false

    var body: some View {
        VStack {
            if let item = presenter.current {
                banner(item)
                    .padding(.horizontal, AppTheme.pageInset)
                    .padding(.top, 10)
                    .scaleEffect(reduceMotion ? 1 : (appeared ? 1 : 0.96))
                    .opacity(appeared ? 1 : 0)
                    .onAppear {
                        if reduceMotion {
                            appeared = true
                        } else {
                            withAnimation(AppTheme.springPress) { appeared = true }
                        }
                    }
                    .onDisappear { appeared = false }
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)),
                                removal: .opacity
                            )
                    )
                    .onTapGesture { presenter.dismissCurrent() }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(presenter.current != nil)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : AppTheme.springSoft, value: presenter.current?.id)
    }

    private func banner(_ item: QuietMilestonePresenter.Item) -> some View {
        let increased = contrast == .increased
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.kind.symbolName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.accent)
                .symbolRenderingMode(differentiateWithoutColor ? .monochrome : .hierarchical)
                .accessibilityHidden(true)
                .frame(width: 28, alignment: .center)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.quietConfirmTitle(colorScheme, increased: increased))
                BynText(item.body, style: .footnote)
                    .foregroundStyle(AppTheme.labelSecondary(colorScheme, increased: increased))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(CurrencyAmountFormat.plainifying(item.body))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            let shape = RoundedRectangle(cornerRadius: AppTheme.radiusGroup, style: .continuous)
            ZStack {
                if reduceTransparency {
                    shape.fill(AppTheme.cardOpaque(colorScheme))
                } else {
                    shape.fill(.regularMaterial)
                }
                shape.strokeBorder(
                    Color.primary.opacity(increased ? 0.35 : 0.12),
                    lineWidth: increased ? AppTheme.borderWidth * 1.5 : AppTheme.borderWidth
                )
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            CurrencyAmountFormat.plainifying(
                L10n.string(item.kind.a11yKey) + ". " + item.title + ". " + item.body
            )
        )
        .accessibilityAddTraits(.isStaticText)
    }
}
