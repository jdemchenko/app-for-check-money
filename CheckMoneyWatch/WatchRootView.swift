import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject private var store: WatchStore
    /// 0 = dictate, 1 = balance, 2 = recent
    @State private var page: Int = 0

    var body: some View {
        TabView(selection: $page) {
            WatchDictateView()
                .tag(0)
            WatchBalanceView()
                .tag(1)
            WatchRecentView()
                .tag(2)
        }
        .tabViewStyle(.verticalPage)
        .onAppear {
            store.requestRefresh()
            consumeQuickAction()
        }
        .onReceive(NotificationCenter.default.publisher(for: .watchStartDictate)) { _ in
            page = 0
        }
    }

    private func consumeQuickAction() {
        guard WatchQuickAction.consume() == .dictate else { return }
        page = 0
        NotificationCenter.default.post(name: .watchStartDictate, object: nil)
    }
}
