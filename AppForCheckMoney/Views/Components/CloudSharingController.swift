import SwiftUI
import CloudKit
import UIKit

/// Host that presents `UICloudSharingController` for invite / manage / stop-sharing.
struct CloudSharingView: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer
    var onShareUpdated: (CKShare?) -> Void
    var onDismiss: () -> Void

    func makeUIViewController(context: Context) -> CloudSharingHostController {
        let host = CloudSharingHostController()
        host.share = share
        host.container = container
        host.onShareUpdated = onShareUpdated
        host.onDismiss = onDismiss
        return host
    }

    func updateUIViewController(_ uiViewController: CloudSharingHostController, context: Context) {
        uiViewController.share = share
        uiViewController.container = container
        uiViewController.onShareUpdated = onShareUpdated
        uiViewController.onDismiss = onDismiss
    }
}

final class CloudSharingHostController: UIViewController, UICloudSharingControllerDelegate, UIAdaptivePresentationControllerDelegate {
    var share: CKShare?
    var container: CKContainer?
    var onShareUpdated: ((CKShare?) -> Void)?
    var onDismiss: (() -> Void)?
    private var didPresent = false
    private var didFinish = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didPresent, let share, let container else { return }
        didPresent = true
        let controller = UICloudSharingController(share: share, container: container)
        controller.delegate = self
        controller.availablePermissions = [.allowReadWrite, .allowPrivate]
        controller.popoverPresentationController?.sourceView = view
        controller.presentationController?.delegate = self
        present(controller, animated: true)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish(updated: share)
    }

    func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
        onShareUpdated?(csc.share)
    }

    func itemTitle(for csc: UICloudSharingController) -> String? {
        (csc.share?[CKShare.SystemFieldKey.title] as? String)
            ?? L10n.string("share.defaultName")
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
