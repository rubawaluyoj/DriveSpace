import Foundation

struct ICloudDriveStore {
    func listFiles() async throws -> [ICloudDriveFile] {
        try await Task.detached(priority: .utility) {
            try Self.listFilesSynchronously()
        }.value
    }

    func uploadFile(from sourceURL: URL, fileName: String) async throws -> URL {
        try await Task.detached(priority: .utility) {
            try Self.uploadFileSynchronously(from: sourceURL, fileName: fileName)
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

    private static func listFilesSynchronously() throws -> [ICloudDriveFile] {
        let directory = try backupDirectory()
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
            guard values?.isDirectory != true else { return nil }

            return ICloudDriveFile(
                url: url,
                name: url.lastPathComponent,
                byteCount: Int64(values?.fileSize ?? 0),
                isUploaded: values?.ubiquitousItemIsUploaded ?? false
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func uploadFileSynchronously(from sourceURL: URL, fileName: String) throws -> URL {
        let fileManager = FileManager.default
        let directory = try backupDirectory()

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
