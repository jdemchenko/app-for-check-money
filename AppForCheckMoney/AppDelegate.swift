import UIKit
import CloudKit

/// Accepts CloudKit share invitations (family budget / shared goals).
/// Requires `CKSharingSupported` in Info.plist + CloudKit on the iPhone app target only.
///
/// With `UIApplicationSceneManifest`, iOS prefers the scene delegate callback. Keep this
/// AppDelegate path as a fallback and wire `SceneDelegate` via `configurationForConnecting`.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Needed for CKDatabaseSubscription silent pushes on the shared DB.
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(
            name: "Default Configuration",
            sessionRole: connectingSceneSession.role
        )
        configuration.delegateClass = SceneDelegate.self
        // Cold start via share link can land metadata on the connecting options before
        // SceneDelegate.scene(_:willConnectTo:options:) runs; handle both safely (deduped).
        if ProductFeatures.sharedBudgetEnabled, let metadata = options.cloudKitShareMetadata {
            SharedBudgetService.shared.acceptShare(metadata: metadata, source: "app.connectingOptions")
        }
        return configuration
    }

    func application(
        _ application: UIApplication,
        userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        guard ProductFeatures.sharedBudgetEnabled else { return }
        SharedBudgetService.shared.acceptShare(
            metadata: cloudKitShareMetadata,
            source: "app.userDidAccept"
        )
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        // Shared-DB silent pushes (CKDatabaseSubscription) refresh the family budget cache.
        let isCloudKit = userInfo["ck"] != nil || CKNotification(fromRemoteNotificationDictionary: userInfo) != nil
        if isCloudKit, ProductFeatures.sharedBudgetEnabled {
            SharedBudgetService.shared.syncFromCloud()
        }
        completionHandler(isCloudKit ? .newData : .noData)
    }
}
