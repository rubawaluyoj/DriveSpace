import Foundation
import Photos

@MainActor
enum PhotoDeletionService {
    static func deleteAssets(identifiers: [String]) async throws -> Int {
        let uniqueIDs = Array(Set(identifiers))
        guard !uniqueIDs.isEmpty else { return 0 }

        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let finalStatus: PHAuthorizationStatus
        if access == .notDetermined {
            finalStatus = await withCheckedContinuation { continuation in
                PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                    continuation.resume(returning: status)
                }
            }
        } else {
            finalStatus = access
        }

        guard finalStatus == .authorized || finalStatus == .limited else {
            throw DriveSpaceError.photosPermissionDenied
        }

        let assets = PHAsset.fetchAssets(withLocalIdentifiers: uniqueIDs, options: nil)
        guard assets.count == uniqueIDs.count else {
            throw DriveSpaceError.noPhotosFound
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.deleteAssets(assets)
            }, completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: DriveSpaceError.photosPermissionDenied)
                }
            })
        }
        return uniqueIDs.count
    }
}
