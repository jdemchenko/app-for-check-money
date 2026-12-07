import SwiftUI

/// Quiet top toast for account-limit notices while the app is on screen.
@MainActor
final class LimitNoticePresenter: ObservableObject {
    static let shared = LimitNoticePresenter()

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let body: String
    }

    @Published private(set) var current: Item?

    private var queue: [Item] = []
    private var dismissTask: Task<Void, Never>?

    func present(title: String, body: String) {
        let item = Item(title: title, body: body)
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

    var body: some View {
        VStack {
            if let item = presenter.current {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    // Body may include amounts — keep glyph-safe even if a caller slips PUA in.
                    BynText(item.body, style: .footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(CurrencyAmountFormat.plainifying(item.body))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .quietGlassSurface(corner: AppTheme.cornerMedium)
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { presenter.dismissCurrent() }
                .accessibilityAddTraits(.isStaticText)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(presenter.current != nil)
    }
}
