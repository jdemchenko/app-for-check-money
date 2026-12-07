import SwiftUI

@main
struct CheckMoneyWatchApp: App {
    @ObservedObject private var store = WatchStore.shared

    init() {
        BynCurrencySymbol.registerFontIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
        }
    }
}
