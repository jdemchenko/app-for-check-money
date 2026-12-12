import UIKit
import CloudKit

/// Accepts CloudKit share invitations (family budget). Required for CKShare deep links.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        true
    }

    func application(
        _ application: UIApplication,
        userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        SharedBudgetService.shared.acceptShare(metadata: cloudKitShareMetadata)
    }
}
