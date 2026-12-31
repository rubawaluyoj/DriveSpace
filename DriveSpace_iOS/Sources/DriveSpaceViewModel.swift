import Foundation
import Combine
import Photos
import GoogleSignIn
import UIKit
import UniformTypeIdentifiers

@MainActor
final class DriveSpaceViewModel: ObservableObject {
    @Published var isSignedIn = false
    @Published var accountEmail: String?
    @Published var quota: StorageQuota?
    @Published var files: [DriveFile] = []
    @Published var isWorking = false
    @Published var statusMessage = ""
    @Published var errorMessage: String?
    @Published var pendingPhotoDeletionCount = 0
    @Published var showDeleteConfirmation = false
    @Published var downloadedURL: URL?
    @Published var downloadedFileName: String?

    private var backupFolderID: String?
    private var pendingPhotoIdentifiers: [String] = []

    func restoreSignIn() async {
        guard Self.oauthIsConfigured else { return }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: AppConfig.googleClientID)
        GIDSignIn.sharedInstance.restorePreviousSignIn { [weak self] user, _ in
            guard let user else { return }
            Task { @MainActor in
                guard let self else { return }
                self.isSignedIn = true
                self.accountEmail = user.profile?.email
                await self.refreshDriveData()
            }
        }
    }

    func signIn() async {
        guard Self.oauthIsConfigured else {
            errorMessage = "OAuth Google belum dikonfigurasi. Ikuti bagian 'Konfigurasi Google' di README_ID.md."
            return
        }
        guard let presenter = Self.topViewController() else {
            errorMessage = DriveSpaceError.noPresenter.localizedDescription
            return
        }
        isWorking = true
        statusMessage = "Menghubungkan akun Google…"
        defer { isWorking = false }
        do {
            GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: AppConfig.googleClientID)
            let result = try await GIDSignIn.sharedInstance.signIn(
                withPresenting: presenter,
                hint: nil,
                additionalScopes: [AppConfig.driveScope]
            )
            isSignedIn = true
            accountEmail = result.user.profile?.email
            statusMessage = "Akun Google terhubung."
            await refreshDriveData()
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = ""
        }
    }

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        isSignedIn = false
        accountEmail = nil
        quota = nil
        files = []
        backupFolderID = nil
        pendingPhotoIdentifiers = []
        pendingPhotoDeletionCount = 0
        downloadedURL = nil
    }

    func refreshDriveData() async {
        guard isSignedIn || GIDSignIn.sharedInstance.currentUser != nil else { return }
        isWorking = true
        statusMessage = "Memeriksa penyimpanan Google Drive…"
        defer {
            isWorking = false
            statusMessage = ""
        }
        do {
            let api = try await makeDriveAPI()
            async let fetchedQuota = api.fetchQuota()
            let folderID = try await api.ensureBackupFolder()
            let fetchedFiles = try await api.listFiles(in: folderID)
            let quotaResult = try await fetchedQuota
            backupFolderID = folderID
            quota = quotaResult.storageQuota
            accountEmail = quotaResult.user?.emailAddress ?? accountEmail
            files = fetchedFiles
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func uploadMedia(_ pickedItems: [PickedMedia]) async {
        guard !pickedItems.isEmpty else { return }
        isWorking = true
        pendingPhotoIdentifiers = []
        statusMessage = "Menyiapkan backup…"
        defer {
            isWorking = false
            if !showDeleteConfirmation { statusMessage = "" }
        }
        do {
            let api = try await makeDriveAPI()
            let folderID = try await backupFolder(api: api)
            var successfulCount = 0
            for (index, media) in pickedItems.enumerated() {
                statusMessage = "Mengunggah \(index + 1) dari \(pickedItems.count): \(media.name)"
                let size = try fileSize(at: media.url)
                let uploaded = try await api.uploadFile(
                    from: media.url,
                    fileName: media.name,
                    mimeType: media.mimeType,
                    folderID: folderID
                )
                _ = try await api.verifyUploadedFile(id: uploaded.id, expectedSize: size)
                successfulCount += 1
                if let identifier = media.assetIdentifier {
                    pendingPhotoIdentifiers.append(identifier)
                }
                try? FileManager.default.removeItem(at: media.url)
            }
            pendingPhotoDeletionCount = pendingPhotoIdentifiers.count
            statusMessage = "Berhasil backup dan memverifikasi \(successfulCount) file di Google Drive."
            await reloadFilesAndQuota(api: api, folderID: folderID)
            if pendingPhotoDeletionCount > 0 {
                showDeleteConfirmation = true
            }
        } catch {
            errorMessage = "Backup berhenti. File yang sudah berhasil tetap tersimpan di Drive. File asli tidak dihapus.\n\(error.localizedDescription)"
        }
    }

    func uploadDocuments(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isWorking = true
        statusMessage = "Menyiapkan file…"
        defer {
            isWorking = false
            statusMessage = ""
        }
        do {
            let api = try await makeDriveAPI()
            let folderID = try await backupFolder(api: api)
            for (index, sourceURL) in urls.enumerated() {
                let temporaryURL = try copyImportedFileToTemporaryDirectory(sourceURL)
                defer { try? FileManager.default.removeItem(at: temporaryURL) }
                let size = try fileSize(at: temporaryURL)
                let mime = mimeType(for: temporaryURL)
                statusMessage = "Mengunggah file \(index + 1) dari \(urls.count): \(sourceURL.lastPathComponent)"
                let uploaded = try await api.uploadFile(
                    from: temporaryURL,
                    fileName: sourceURL.lastPathComponent,
                    mimeType: mime,
                    folderID: folderID
                )
                _ = try await api.verifyUploadedFile(id: uploaded.id, expectedSize: size)
            }
            statusMessage = "Semua file berhasil diunggah dan diverifikasi."
            await reloadFilesAndQuota(api: api, folderID: folderID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func download(_ file: DriveFile) async {
        isWorking = true
        statusMessage = "Mengunduh \(file.name)…"
        defer {
            isWorking = false
            statusMessage = ""
        }
        do {
            let api = try await makeDriveAPI()
            let localURL = try await api.downloadFile(file)
            downloadedURL = localURL
            downloadedFileName = file.name
            statusMessage = "Unduhan siap. Gunakan tombol Bagikan/Simpan ke Files."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteBackedUpOriginalPhotos() async {
        let identifiers = pendingPhotoIdentifiers
        guard !identifiers.isEmpty else { return }
        isWorking = true
        statusMessage = "Meminta izin dan menghapus foto asli yang sudah dibackup…"
        defer {
            isWorking = false
            statusMessage = ""
        }
        do {
            let deletedCount = try await PhotoDeletionService.deleteAssets(identifiers: identifiers)
            pendingPhotoIdentifiers = []
            pendingPhotoDeletionCount = 0
            showDeleteConfirmation = false
            statusMessage = "Selesai. \(deletedCount) foto/video asli dihapus dari Perpustakaan Foto."
        } catch {
            errorMessage = "Penghapusan dibatalkan/gagal. File backup di Google Drive tetap aman.\n\(error.localizedDescription)"
        }
    }

    func cancelPhotoDeletion() {
        pendingPhotoIdentifiers = []
        pendingPhotoDeletionCount = 0
        showDeleteConfirmation = false
        statusMessage = "Foto asli tetap disimpan di iPhone. Backup di Drive tetap tersedia."
    }

    private func makeDriveAPI() async throws -> GoogleDriveAPI {
        guard let user = GIDSignIn.sharedInstance.currentUser else { throw DriveSpaceError.notSignedIn }
        let freshUser: GIDGoogleUser = try await withCheckedThrowingContinuation { continuation in
            user.refreshTokensIfNeeded { refreshedUser, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let refreshedUser {
                    continuation.resume(returning: refreshedUser)
                } else {
                    continuation.resume(throwing: DriveSpaceError.notSignedIn)
                }
            }
        }
        guard freshUser.grantedScopes?.contains(AppConfig.driveScope) == true else {
            guard let presenter = Self.topViewController() else { throw DriveSpaceError.noPresenter }
            let updated = try await freshUser.addScopes([AppConfig.driveScope], presenting: presenter)
            return GoogleDriveAPI(accessToken: updated.user.accessToken.tokenString)
        }
        return GoogleDriveAPI(accessToken: freshUser.accessToken.tokenString)
    }

    private func backupFolder(api: GoogleDriveAPI) async throws -> String {
        if let backupFolderID { return backupFolderID }
        let id = try await api.ensureBackupFolder()
        backupFolderID = id
        return id
    }

    private func reloadFilesAndQuota(api: GoogleDriveAPI, folderID: String) async {
        do {
            async let latestQuota = api.fetchQuota()
            let latestFiles = try await api.listFiles(in: folderID)
            let quotaResult = try await latestQuota
            files = latestFiles
            quota = quotaResult.storageQuota
        } catch {
            // Upload success has already been verified; a refresh failure should not undo it.
            statusMessage = "Upload berhasil, tetapi daftar/kuota belum berhasil diperbarui. Tarik ulang atau tekan Segarkan."
        }
    }

    private func fileSize(at url: URL) throws -> Int64 {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.size] as? NSNumber)?.int64Value ?? 0
    }

    private func mimeType(for url: URL) -> String {
        let ext = url.pathExtension
        if let type = UTType(filenameExtension: ext), let mime = type.preferredMIMEType { return mime }
        return "application/octet-stream"
    }

    private func copyImportedFileToTemporaryDirectory(_ source: URL) throws -> URL {
        let hasAccess = source.startAccessingSecurityScopedResource()
        defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
        let safeName = source.lastPathComponent.isEmpty ? "file-upload" : source.lastPathComponent
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("DriveSpace-\(UUID().uuidString)-\(safeName)")
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    private static var oauthIsConfigured: Bool {
        !AppConfig.googleClientID.contains("REPLACE_WITH") && AppConfig.googleClientID.contains(".apps.googleusercontent.com")
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard let root = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else { return nil }
        return topController(from: root)
    }

    private static func topController(from controller: UIViewController) -> UIViewController {
        if let presented = controller.presentedViewController { return topController(from: presented) }
        if let navigation = controller as? UINavigationController, let visible = navigation.visibleViewController {
            return topController(from: visible)
        }
        if let tabs = controller as? UITabBarController, let selected = tabs.selectedViewController {
            return topController(from: selected)
        }
        return controller
    }
}
