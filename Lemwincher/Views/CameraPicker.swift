import SwiftUI
import UIKit
import AVFoundation

/// Prise de photo (étiquette de prix, ticket) avec l'appareil photo ; sans lui, ou si son accès est refusé
/// (l'écran resterait noir), la photothèque.
struct CameraPicker: UIViewControllerRepresentable {
    /// Appelé avec la photo, ou nil si l'utilisateur annule.
    let onFinish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        let access = AVCaptureDevice.authorizationStatus(for: .video)
        let usable = UIImagePickerController.isSourceTypeAvailable(.camera) && access != .denied && access != .restricted
        picker.sourceType = usable ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {
        context.coordinator.onFinish = onFinish
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onFinish: (UIImage?) -> Void

        init(onFinish: @escaping (UIImage?) -> Void) {
            self.onFinish = onFinish
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}
