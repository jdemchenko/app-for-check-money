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
            openDictatePageIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .watchStartDictate)) { _ in
            page = 0
        }
        .onChange(of: store.pendingDictateLaunch) { _, pending in
            guard pending else { return }
            page = 0
        }
    }

    /// Switch to Dictate without consuming the launch flag - Dictate view starts the mic.
    private func openDictatePageIfNeeded() {
        if store.pendingDictateLaunch || WatchQuickAction.peek() == .dictate {
            page = 0
        }
    }
}
