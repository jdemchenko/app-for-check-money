import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject private var store: WatchStore

    var body: some View {
        // Mic first; swipe up for Recent (watchOS vertical pages).
        // Unhooked in 4d179e2 for dictate-only; re-exposed for release glance.
        TabView {
            WatchDictateView()
            WatchRecentView()
        }
        .tabViewStyle(.verticalPage)
        .onAppear { store.requestRefresh() }
    }
}
