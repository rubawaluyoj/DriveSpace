import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct PhotoLibraryPicker: UIViewControllerRepresentable {
    let onPicked: ([PickedMedia]) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPicked: onPicked, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.selectionLimit = 0
        configuration.filter = .any(of: [.images, .videos])
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let onPicked: ([PickedMedia]) -> Void
        private let onCancel: () -> Void

        init(onPicked: @escaping ([PickedMedia]) -> Void, onCancel: @escaping () -> Void) {
            self.onPicked = onPicked
            self.onCancel = onCancel
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard !results.isEmpty else {
                onCancel()
                return
            }

            let group = DispatchGroup()
            let lock = NSLock()
            var picked: [PickedMedia] = []

            for result in results {
                let provider = result.itemProvider
                let typeIdentifier = provider.registeredTypeIdentifiers.first(where: { identifier in
                    guard let type = UTType(identifier) else { return false }
                    return type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .video)
                }) ?? provider.registeredTypeIdentifiers.first

                guard let typeIdentifier else { continue }
                group.enter()
                provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { sourceURL, _ in
                    defer { group.leave() }
                    guard let sourceURL else { return }
                    let originalExtension = sourceURL.pathExtension.isEmpty ? "bin" : sourceURL.pathExtension
                    let fileName = "\(UUID().uuidString).\(originalExtension)"
                    let destination = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
                    do {
                        try FileManager.default.copyItem(at: sourceURL, to: destination)
                        let mime = UTType(typeIdentifier)?.preferredMIMEType ?? "application/octet-stream"
                        let item = PickedMedia(
                            url: destination,
                            name: sourceURL.lastPathComponent.isEmpty ? fileName : sourceURL.lastPathComponent,
                            mimeType: mime,
                            assetIdentifier: result.assetIdentifier
                        )
                        lock.lock()
                        picked.append(item)
                        lock.unlock()
                    } catch {
                        // Failed items are omitted; the user is told how many were imported.
                    }
                }
            }

            group.notify(queue: .main) {
                self.onPicked(picked)
            }
        }
    }
}
