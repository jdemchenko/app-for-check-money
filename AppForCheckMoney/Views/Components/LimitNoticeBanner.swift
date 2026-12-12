import SwiftUI

/// Quiet top toast for account-limit notices while the app is on screen.
@MainActor
final class LimitNoticePresenter: ObservableObject {
    static let shared = LimitNoticePresenter()

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let kind: CalmTone.LimitKind
        let title: String
        let body: String
    }

    @Published private(set) var current: Item?

    private var queue: [Item] = []
    private var dismissTask: Task<Void, Never>?

    func present(kind: CalmTone.LimitKind, title: String, body: String) {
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
        withAnimation(AppTheme.springFluid) {
            current = nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.dequeueNext()
        }
    }

    private func show(_ item: Item) {
        withAnimation(AppTheme.springFluid) {
            current = item
        }
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_200_000_000)
            guard !Task.isCancelled, current?.id == item.id else { return }
            dismissCurrent()
        }
    }

    private func dequeueNext() {
        guard current == nil, !queue.isEmpty else { return }
        show(queue.removeFirst())
    }
}

struct LimitNoticeBannerOverlay: View {
    @ObservedObject private var presenter = LimitNoticePresenter.shared
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack {
            if let item = presenter.current {
                banner(item)
                    .padding(.horizontal, AppTheme.pageInset)
                    .padding(.top, 10)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .top).combined(with: .opacity)
                    )
                    .onTapGesture { presenter.dismissCurrent() }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(presenter.current != nil)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : AppTheme.springFluid, value: presenter.current?.id)
    }

    private func banner(_ item: LimitNoticePresenter.Item) -> some View {
        let calm = settings.calmModeEnabled
        let increased = contrast == .increased
        let ink = calm
            ? AppTheme.accent
            : AppTheme.moneyInk(isIncome: false, differentiateWithoutColor: differentiateWithoutColor)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: CalmTone.limitSymbol(kind: item.kind, calm: calm))
                .font(.title3.weight(.semibold))
                .foregroundStyle(ink)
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
            CurrencyAmountFormat.plainifying(item.title + ". " + item.body)
        )
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("limit.notice.banner")
    }
}
