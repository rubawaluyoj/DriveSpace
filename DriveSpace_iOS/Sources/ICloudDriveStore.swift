import Foundation

struct ICloudDriveStore {
    func listFiles(in folderURL: URL? = nil) async throws -> [ICloudDriveFile] {
        try await Task.detached(priority: .utility) {
            try Self.listFilesSynchronously(in: folderURL)
        }.value
    }

    func createFolder(named name: String, in folderURL: URL? = nil) async throws -> URL {
        try await Task.detached(priority: .utility) {
            try Self.createFolderSynchronously(named: name, in: folderURL)
        }.value
    }

    func moveFile(_ file: ICloudDriveFile, to folderURL: URL?) async throws {
        try await Task.detached(priority: .utility) {
            try Self.moveFileSynchronously(file.url, to: folderURL)
        }.value
    }

    func uploadFile(from sourceURL: URL, fileName: String, in folderURL: URL? = nil) async throws -> URL {
        try await Task.detached(priority: .utility) {
            try Self.uploadFileSynchronously(from: sourceURL, fileName: fileName, in: folderURL)
        }.value
    }

    func downloadFile(_ file: ICloudDriveFile) async throws -> URL {
        try await Task.detached(priority: .utility) {
            try Self.downloadFileSynchronously(file.url, fileName: file.name)
        }.value
    }

    func deleteFile(_ file: ICloudDriveFile) async throws {
        try await Task.detached(priority: .utility) {
            try Self.deleteFileSynchronously(file.url)
        }.value
    }

    private static func deleteFileSynchronously(_ fileURL: URL) throws {
        let fileManager = FileManager.default
        guard fileURL.standardizedFileURL.path.hasPrefix(try backupDirectory().standardizedFileURL.path + "/") else {
            throw DriveSpaceError.server("Lokasi file iCloud tidak valid.")
        }
        try fileManager.removeItem(at: fileURL)
    }

    private static func backupDirectory() throws -> URL {
        let fileManager = FileManager.default
        guard fileManager.ubiquityIdentityToken != nil,
              let containerURL = fileManager.url(
                forUbiquityContainerIdentifier: nil
              ) else {
            throw DriveSpaceError.iCloudUnavailable
        }

        let documentsURL = containerURL.appendingPathComponent("Documents", isDirectory: true)
        let backupURL = documentsURL.appendingPathComponent("DriveSpace Backup", isDirectory: true)
        try fileManager.createDirectory(at: backupURL, withIntermediateDirectories: true)
        return backupURL
    }

    private static func validatedDirectory(_ folderURL: URL?) throws -> URL {
        let root = try backupDirectory().standardizedFileURL
        let directory = (folderURL ?? root).standardizedFileURL
        guard directory.path == root.path || directory.path.hasPrefix(root.path + "/") else {
            throw DriveSpaceError.server("Folder iCloud berada di luar folder DriveSpace Backup.")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw DriveSpaceError.server("Folder tujuan iCloud tidak ditemukan.")
        }
        return directory
    }

    private static func createFolderSynchronously(named name: String, in folderURL: URL?) throws -> URL {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName = (trimmedName as NSString).lastPathComponent
        guard !safeName.isEmpty, safeName == trimmedName else {
            throw DriveSpaceError.server("Nama folder tidak valid.")
        }
        let directory = try validatedDirectory(folderURL)
        let destination = directory.appendingPathComponent(safeName, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw DriveSpaceError.server("Folder dengan nama tersebut sudah ada.")
        }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        return destination
    }

    private static func moveFileSynchronously(_ sourceURL: URL, to folderURL: URL?) throws {
        let root = try backupDirectory().standardizedFileURL
        let source = sourceURL.standardizedFileURL
        guard source.path.hasPrefix(root.path + "/") else {
            throw DriveSpaceError.server("File sumber iCloud tidak berada di folder DriveSpace Backup.")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            throw DriveSpaceError.server("Hanya file yang dapat dipindahkan.")
        }
        let destinationFolder = try validatedDirectory(folderURL)
        guard source.deletingLastPathComponent().standardizedFileURL != destinationFolder else { return }
        let destination = uniqueDestination(in: destinationFolder, fileName: source.lastPathComponent)
        try FileManager.default.moveItem(at: source, to: destination)
    }

    private static func listFilesSynchronously(in folderURL: URL?) throws -> [ICloudDriveFile] {
        let directory = try validatedDirectory(folderURL)
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [
                .isDirectoryKey,
                .fileSizeKey,
                .ubiquitousItemIsUploadedKey,
                .contentModificationDateKey
            ],
            options: [.skipsHiddenFiles]
        )

        return urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: [
                .isDirectoryKey,
                .fileSizeKey,
                .ubiquitousItemIsUploadedKey
            ])
            return ICloudDriveFile(
                url: url,
                name: url.lastPathComponent,
                byteCount: Int64(values?.fileSize ?? 0),
                isUploaded: values?.ubiquitousItemIsUploaded ?? false,
                isDirectory: values?.isDirectory ?? false
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func uploadFileSynchronously(from sourceURL: URL, fileName: String, in folderURL: URL?) throws -> URL {
        let fileManager = FileManager.default
        let directory = try validatedDirectory(folderURL)

        let safeName = (fileName as NSString).lastPathComponent
        guard !safeName.isEmpty else {
            throw DriveSpaceError.server("Nama file untuk iCloud tidak valid.")
        }

        let destinationURL = uniqueDestination(in: directory, fileName: safeName)
        let fileExtension = (safeName as NSString).pathExtension
        let stagingName = fileExtension.isEmpty
            ? "DriveSpace-\(UUID().uuidString)"
            : "DriveSpace-\(UUID().uuidString).\(fileExtension)"
        let stagingURL = fileManager.temporaryDirectory.appendingPathComponent(stagingName)

        try fileManager.copyItem(at: sourceURL, to: stagingURL)

        do {
            // This moves the staging copy into the ubiquity container and lets iCloud
            // synchronize it. The caller's original file is never moved or deleted.
            try fileManager.setUbiquitous(true, itemAt: stagingURL, destinationURL: destinationURL)
            return destinationURL
        } catch {
            try? fileManager.removeItem(at: stagingURL)
            throw error
        }
    }

    private static func downloadFileSynchronously(_ fileURL: URL, fileName: String) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.startDownloadingUbiquitousItem(at: fileURL)

        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline {
            let values = try? fileURL.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
            if values?.ubiquitousItemDownloadingStatus == .current {
                let destinationURL = fileManager.temporaryDirectory
                    .appendingPathComponent("DriveSpace-Download-\(UUID().uuidString)")
                    .appendingPathComponent(fileName)
                try fileManager.createDirectory(
                    at: destinationURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try fileManager.copyItem(at: fileURL, to: destinationURL)
                return destinationURL
            }
            Thread.sleep(forTimeInterval: 1)
        }

        throw DriveSpaceError.iCloudDownloadPending
    }

    private static func uniqueDestination(in directory: URL, fileName: String) -> URL {
        let fileManager = FileManager.default
        let original = fileName as NSString
        let baseName = original.deletingPathExtension
        let fileExtension = original.pathExtension

        var candidate = directory.appendingPathComponent(fileName)
        var suffix = 2
        while fileManager.fileExists(atPath: candidate.path) {
            let name = fileExtension.isEmpty
                ? "\(baseName) (\(suffix))"
                : "\(baseName) (\(suffix)).\(fileExtension)"
            candidate = directory.appendingPathComponent(name)
            suffix += 1
        }
        return candidate
    }
}
