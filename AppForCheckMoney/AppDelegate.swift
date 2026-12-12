import UIKit
import CloudKit

/// Accepts CloudKit share invitations (family budget / shared goals).
/// Requires `CKSharingSupported` in Info.plist + CloudKit on the iPhone app target only.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // CKShare accept (including cold start) arrives in userDidAcceptCloudKitShareWith.
        true
    }

    func application(
        _ application: UIApplication,
        userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        SharedBudgetService.shared.acceptShare(metadata: cloudKitShareMetadata)
    }
}
