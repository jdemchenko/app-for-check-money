import UIKit
import CloudKit

/// Scene-lifecycle entry for CKShare acceptance.
///
/// SwiftUI apps that declare `UIApplicationSceneManifest` must implement
/// `windowScene(_:userDidAcceptCloudKitShareWith:)` (and cold-start
/// `connectionOptions.cloudKitShareMetadata`). AppDelegate alone is not called
/// when scenes are active — that left participants on "Not connected" after Open.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        // Do not create a UIWindow — SwiftUI `WindowGroup` owns the scene window.
        if ProductFeatures.sharedBudgetEnabled, let metadata = connectionOptions.cloudKitShareMetadata {
            SharedBudgetService.shared.acceptShare(metadata: metadata, source: "scene.willConnect")
        }
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        guard ProductFeatures.sharedBudgetEnabled else { return }
        SharedBudgetService.shared.acceptShare(
            metadata: cloudKitShareMetadata,
            source: "scene.userDidAccept"
        )
    }
}
