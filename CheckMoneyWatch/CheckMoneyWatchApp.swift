import AppIntents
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

/// Watch App Shortcuts — Action Button / Smart Stack discoverability.
struct WatchCheckMoneyShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WatchOpenDictateIntent(),
            phrases: [
                "Dictate in \(.applicationName)",
                "Log expense in \(.applicationName)",
                "Add spend in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource(
                "watch.intent.dictate.short",
                defaultValue: "Dictate"
            ),
            systemImageName: "mic.fill"
        )
    }
}
