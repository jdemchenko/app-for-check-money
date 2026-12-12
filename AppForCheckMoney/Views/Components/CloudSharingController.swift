import SwiftUI
import CloudKit
import UIKit

/// Host that presents `UICloudSharingController` for invite / manage / stop-sharing.
/// Expects an already-saved `CKShare` (root + share written via `CKModifyRecordsOperation`)
/// in the same container as the custom zone. Copy Link needs a non-nil `share.url`.
struct CloudSharingView: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer
    var onShareUpdated: (CKShare?) -> Void
    var onFailed: ((Error) -> Void)? = nil
    var onDismiss: () -> Void

    func makeUIViewController(context: Context) -> CloudSharingHostController {
        let host = CloudSharingHostController()
        host.share = share
        host.container = container
        host.onShareUpdated = onShareUpdated
        host.onFailed = onFailed
        host.onDismiss = onDismiss
        return host
    }

    func updateUIViewController(_ uiViewController: CloudSharingHostController, context: Context) {
        uiViewController.share = share
        uiViewController.container = container
        uiViewController.onShareUpdated = onShareUpdated
        uiViewController.onFailed = onFailed
        uiViewController.onDismiss = onDismiss
    }
}

final class CloudSharingHostController: UIViewController, UICloudSharingControllerDelegate, UIAdaptivePresentationControllerDelegate {
    var share: CKShare?
    var container: CKContainer?
    var onShareUpdated: ((CKShare?) -> Void)?
    var onFailed: ((Error) -> Void)?
    var onDismiss: (() -> Void)?
    private var didPresent = false
    private var didFinish = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didPresent, let share, let container else { return }
        didPresent = true

        // Share is already persisted (createBudget / ensureOwnerShareReady). Use the
        // saved-share initializer so Manage access / Copy Link see a real share URL.
        // preparationHandler is only for first create-without-prior-save; we save first.
        let controller = UICloudSharingController(share: share, container: container)
        controller.delegate = self
        // Private family invite + optional public link; read/write for co-owners of the ledger.
        controller.availablePermissions = [
            .allowPrivate,
            .allowPublic,
            .allowReadOnly,
            .allowReadWrite,
        ]
        controller.popoverPresentationController?.sourceView = view
        controller.popoverPresentationController?.sourceRect = CGRect(
            x: view.bounds.midX,
            y: view.bounds.midY,
            width: 1,
            height: 1
        )
        controller.presentationController?.delegate = self
        present(controller, animated: true)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish(updated: share)
    }

    func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
        SharedCloudKitError.logCloudKit(error)
        onFailed?(error)
        onShareUpdated?(csc.share)
    }

    func itemTitle(for csc: UICloudSharingController) -> String? {
        (csc.share?[CKShare.SystemFieldKey.title] as? String)
            ?? L10n.string("share.defaultName")
    }

    func itemType(for csc: UICloudSharingController) -> String? {
        L10n.string("share.title")
    }

    func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
        onShareUpdated?(csc.share)
    }

    func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
        finish(updated: nil)
    }

    private func finish(updated: CKShare?) {
        guard !didFinish else { return }
        didFinish = true
        onShareUpdated?(updated)
        onDismiss?()
    }
}
