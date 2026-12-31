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
    @Published var selectedDestination: BackupDestination = .googleDrive
    @Published var iCloudFiles: [ICloudDriveFile] = []
    @Published var googleFolderStack: [DriveFile] = []
    @Published var iCloudFolderStack: [ICloudDriveFile] = []
    @Published var iCloudIsAvailable = false
    @Published var iCloudStatusMessage = "Memeriksa iCloud Drive…"
    @Published var fileThumbnails: [String: UIImage] = [:]

    private var loadingThumbnailIDs = Set<String>()
    private let iCloudStore = ICloudDriveStore()
    private var backupFolderID: String?
    private var pendingPhotoIdentifiers: [String] = []

    var googleRootFolderID: String? { backupFolderID }
    var currentGoogleFolderID: String? { googleFolderStack.last?.id ?? backupFolderID }
    var currentICloudFolderURL: URL? { iCloudFolderStack.last?.url }

    func restoreSignIn() async {
        guard Self.oauthIsConfigured else { return }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: AppConfig.googleClientID)
        GIDSignIn.sharedInstance.restorePreviousSignIn { [weak self] user, _ in
            guard let user else { return }
            Task { @MainActor in
                guard let self else { return }
                self.isSignedIn = true
                self.accountEmail = user.profile?.email
                self.selectedDestination = .googleDrive
                await self.refreshDriveData()
            }
        }
    }

    func signIn() async {
        guard Self.oauthIsConfigured else {
            errorMessage = "Konfigurasi OAuth Google belum valid. Periksa GIDClientID dan CFBundleURLSchemes di DriveSpace_iOS/project.yml, lalu build ulang aplikasi."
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
            selectedDestination = .googleDrive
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
        googleFolderStack = []
        pendingPhotoIdentifiers = []
        pendingPhotoDeletionCount = 0
        downloadedURL = nil
        if iCloudIsAvailable {
            selectedDestination = .iCloudDrive
        }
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
            let listingFolderID = googleFolderStack.last?.id ?? folderID
            let fetchedFiles = try await api.listFiles(in: listingFolderID)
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
        if selectedDestination == .iCloudDrive {
            await uploadMediaToICloud(pickedItems)
            return
        }
        isWorking = true
        pendingPhotoIdentifiers = []
        statusMessage = "Menyiapkan backup…"
        defer {
            isWorking = false
            if !showDeleteConfirmation { statusMessage = "" }
        }
        do {
            let api = try await makeDriveAPI()
            let rootFolderID = try await backupFolder(api: api)
            let folderID = googleFolderStack.last?.id ?? rootFolderID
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
        if selectedDestination == .iCloudDrive {
            await uploadDocumentsToICloud(urls)
            return
        }
        isWorking = true
        statusMessage = "Menyiapkan file…"
        defer {
            isWorking = false
            statusMessage = ""
        }
        do {
            let api = try await makeDriveAPI()
            let rootFolderID = try await backupFolder(api: api)
            let folderID = googleFolderStack.last?.id ?? rootFolderID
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

    func downloadICloudFile(_ file: ICloudDriveFile) async {
        isWorking = true
        statusMessage = "Mengunduh \(file.name) dari iCloud…"
        defer {
            isWorking = false
            statusMessage = ""
        }
        do {
            let localURL = try await iCloudStore.downloadFile(file)
            downloadedURL = localURL
            downloadedFileName = file.name
            statusMessage = "Unduhan siap. Gunakan tombol Bagikan/Simpan ke Files."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadThumbnail(for file: DriveFile) async {
        guard file.thumbnailLink != nil,
              fileThumbnails[file.id] == nil,
              !loadingThumbnailIDs.contains(file.id) else { return }

        loadingThumbnailIDs.insert(file.id)
        defer { loadingThumbnailIDs.remove(file.id) }

        do {
            let api = try await makeDriveAPI()
            guard let data = try await api.downloadThumbnail(file),
                  let image = UIImage(data: data) else { return }
            fileThumbnails[file.id] = image
        } catch {
            // Keep the compact file-type placeholder when Drive has no accessible thumbnail.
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

    func deleteGoogleBackupFile(_ file: DriveFile) async {
        isWorking = true
        statusMessage = "Menghapus \(file.name) dari Google Drive…"
        defer { isWorking = false; statusMessage = "" }
        do {
            let api = try await makeDriveAPI()
            try await api.deleteFile(id: file.id)
            files.removeAll { $0.id == file.id }
            fileThumbnails.removeValue(forKey: file.id)
            let latestQuota = try await api.fetchQuota()
            quota = latestQuota.storageQuota
            statusMessage = "File \(file.name) berhasil dihapus dari Google Drive."
        } catch {
            errorMessage = "File gagal dihapus dari Google Drive.\n\(error.localizedDescription)"
        }
    }

    func openGoogleFolder(_ folder: DriveFile) async {
        guard folder.isFolder else { return }
        googleFolderStack.append(folder)
        await refreshDriveData()
    }

    func goToGoogleRootFolder() async {
        googleFolderStack.removeAll()
        await refreshDriveData()
    }

    func goToGoogleParentFolder() async {
        guard !googleFolderStack.isEmpty else { return }
        googleFolderStack.removeLast()
        await refreshDriveData()
    }

    func openICloudFolder(_ folder: ICloudDriveFile) async {
        guard folder.isDirectory else { return }
        iCloudFolderStack.append(folder)
        await refreshICloudData()
    }

    func goToICloudRootFolder() async {
        iCloudFolderStack.removeAll()
        await refreshICloudData()
    }

    func goToICloudParentFolder() async {
        guard !iCloudFolderStack.isEmpty else { return }
        iCloudFolderStack.removeLast()
        await refreshICloudData()
    }

    func createFolder(named name: String) async {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "Masukkan nama folder."
            return
        }
        isWorking = true
        statusMessage = "Membuat folder…"
        defer { isWorking = false }
        do {
            switch selectedDestination {
            case .googleDrive:
                let api = try await makeDriveAPI()
                let rootID = try await backupFolder(api: api)
                let parentID = googleFolderStack.last?.id ?? rootID
                _ = try await api.createFolder(named: trimmedName, in: parentID)
                files = try await api.listFiles(in: parentID)
            case .iCloudDrive:
                _ = try await iCloudStore.createFolder(named: trimmedName, in: currentICloudFolderURL)
                iCloudFiles = try await iCloudStore.listFiles(in: currentICloudFolderURL)
            }
            statusMessage = "Folder “\(trimmedName)” berhasil dibuat."
        } catch {
            errorMessage = "Folder gagal dibuat.\n\(error.localizedDescription)"
        }
    }

    func moveGoogleFiles(_ fileIDs: [String], to destinationFolderID: String?) async {
        guard !fileIDs.isEmpty else { return }
        isWorking = true
        statusMessage = "Memindahkan \(fileIDs.count) file…"
        defer { isWorking = false }
        do {
            let api = try await makeDriveAPI()
            let rootID = try await backupFolder(api: api)
            let sourceID = googleFolderStack.last?.id ?? rootID
            let targetID = destinationFolderID ?? rootID
            guard sourceID != targetID else {
                statusMessage = "File sudah berada di folder tujuan."
                return
            }
            for fileID in fileIDs {
                try await api.moveFile(id: fileID, fromParentID: sourceID, toParentID: targetID)
            }
            files = try await api.listFiles(in: sourceID)
            statusMessage = "\(fileIDs.count) file berhasil dipindahkan."
        } catch {
            errorMessage = "Pemindahan file Google Drive gagal.\n\(error.localizedDescription)"
        }
    }

    func moveICloudFiles(_ fileIDs: [String], to destinationFolderURL: URL?) async {
        guard !fileIDs.isEmpty else { return }
        isWorking = true
        statusMessage = "Memindahkan \(fileIDs.count) file…"
        defer { isWorking = false }
        do {
            let selectedFiles = iCloudFiles.filter { fileIDs.contains($0.id) && !$0.isDirectory }
            for file in selectedFiles {
                try await iCloudStore.moveFile(file, to: destinationFolderURL)
            }
            iCloudFiles = try await iCloudStore.listFiles(in: currentICloudFolderURL)
            statusMessage = "\(selectedFiles.count) file berhasil dipindahkan."
        } catch {
            errorMessage = "Pemindahan file iCloud gagal.\n\(error.localizedDescription)"
        }
    }

    func deleteICloudBackupFile(_ file: ICloudDriveFile) async {
        isWorking = true
        statusMessage = "Menghapus \(file.name) dari iCloud Drive…"
        defer { isWorking = false; statusMessage = "" }
        do {
            try await iCloudStore.deleteFile(file)
            iCloudFiles.removeAll { $0.id == file.id }
            statusMessage = "File \(file.name) berhasil dihapus dari folder DriveSpace di iCloud."
        } catch {
            errorMessage = "File gagal dihapus dari iCloud Drive.\n\(error.localizedDescription)"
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

    func refreshSelectedStorage() async {
        switch selectedDestination {
        case .googleDrive:
            await refreshDriveData()
        case .iCloudDrive:
            await refreshICloudData()
        }
    }

    func refreshICloudData() async {
        do {
            let latestFiles = try await iCloudStore.listFiles(in: currentICloudFolderURL)
            iCloudFiles = latestFiles
            iCloudIsAvailable = true
            if !isSignedIn {
                selectedDestination = .iCloudDrive
            }
            let fileCount = latestFiles.filter { !$0.isDirectory }.count
            let waiting = latestFiles.filter { !$0.isDirectory && !$0.isUploaded }.count
            if waiting == 0 {
                iCloudStatusMessage = "iCloud Drive aktif • \(fileCount) file tersimpan."
            } else {
                iCloudStatusMessage = "\(fileCount) file terdaftar • \(waiting) menunggu sinkronisasi iCloud."
            }
        } catch {
            iCloudFiles = []
            iCloudIsAvailable = false
            iCloudStatusMessage = error.localizedDescription
        }
    }

    private func uploadMediaToICloud(_ pickedItems: [PickedMedia]) async {
        isWorking = true
        statusMessage = "Menyiapkan backup ke iCloud Drive…"
        defer { isWorking = false }

        do {
            var uploadedCount = 0
            for (index, media) in pickedItems.enumerated() {
                statusMessage = "Menyalin ke iCloud \(index + 1) dari \(pickedItems.count): \(media.name)"
                _ = try await iCloudStore.uploadFile(from: media.url, fileName: media.name, in: currentICloudFolderURL)
                uploadedCount += 1
                try? FileManager.default.removeItem(at: media.url)
            }
            await refreshICloudData()
            statusMessage = "\(uploadedCount) file sudah disalin ke folder iCloud Drive/DriveSpace Backup. Sinkronisasi ke perangkat lain dilanjutkan oleh iCloud."
        } catch {
            errorMessage = "Backup iCloud berhenti. File asli di Perpustakaan Foto tidak dihapus.\n\(error.localizedDescription)"
            statusMessage = ""
            await refreshICloudData()
        }
    }

    private func uploadDocumentsToICloud(_ urls: [URL]) async {
        isWorking = true
        statusMessage = "Menyiapkan file ke iCloud Drive…"
        defer { isWorking = false }

        do {
            var uploadedCount = 0
            for (index, sourceURL) in urls.enumerated() {
                let temporaryURL = try copyImportedFileToTemporaryDirectory(sourceURL)
                defer { try? FileManager.default.removeItem(at: temporaryURL) }
                statusMessage = "Menyalin ke iCloud \(index + 1) dari \(urls.count): \(sourceURL.lastPathComponent)"
                _ = try await iCloudStore.uploadFile(
                    from: temporaryURL,
                    fileName: sourceURL.lastPathComponent,
                    in: currentICloudFolderURL
                )
                uploadedCount += 1
            }
            await refreshICloudData()
            statusMessage = "\(uploadedCount) file sudah disalin ke folder iCloud Drive/DriveSpace Backup. Sinkronisasi ke perangkat lain dilanjutkan oleh iCloud."
        } catch {
            errorMessage = "Backup iCloud berhenti. File sumber tidak dihapus.\n\(error.localizedDescription)"
            statusMessage = ""
            await refreshICloudData()
        }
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
            let latestFiles = try await api.listFiles(in: googleFolderStack.last?.id ?? folderID)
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
        AppConfig.isGoogleOAuthConfigured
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
