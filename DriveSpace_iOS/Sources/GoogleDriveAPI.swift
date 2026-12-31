import Foundation

struct GoogleDriveAPI {
    private let accessToken: String
    private let session: URLSession
    private let chunkSize = 8 * 1024 * 1024 // 8 MiB; valid multiple of Google's 256 KiB chunk requirement.

    init(accessToken: String, session: URLSession = .shared) {
        self.accessToken = accessToken
        self.session = session
    }

    func fetchQuota() async throws -> DriveQuotaResponse {
        var components = URLComponents(string: "https://www.googleapis.com/drive/v3/about")!
        components.queryItems = [URLQueryItem(name: "fields", value: "storageQuota(limit,usage,usageInDrive),user(displayName,emailAddress)")]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(DriveQuotaResponse.self, from: data)
    }

    func ensureBackupFolder() async throws -> String {
        let query = "name = '\(AppConfig.appFolderName)' and mimeType = 'application/vnd.google-apps.folder' and trashed = false"
        var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "pageSize", value: "10"),
            URLQueryItem(name: "fields", value: "files(id,name,mimeType)")
        ]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        let existing = try JSONDecoder().decode(DriveFileList.self, from: data).files ?? []
        if let folder = existing.first { return folder.id }

        var create = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/files?fields=id,name")!)
        create.httpMethod = "POST"
        create.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        create.setValue("application/json", forHTTPHeaderField: "Content-Type")
        create.httpBody = try JSONSerialization.data(withJSONObject: [
            "name": AppConfig.appFolderName,
            "mimeType": "application/vnd.google-apps.folder"
        ])
        let (createData, createResponse) = try await session.data(for: create)
        try validate(createResponse, data: createData)
        let folder = try JSONDecoder().decode(CreatedFolder.self, from: createData)
        return folder.id
    }

    func createFolder(named name: String, in parentID: String) async throws -> DriveFile {
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/files?fields=id,name,mimeType,size,modifiedTime,webViewLink,thumbnailLink")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "name": name,
            "mimeType": "application/vnd.google-apps.folder",
            "parents": [parentID]
        ])
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(DriveFile.self, from: data)
    }

    func moveFile(id: String, fromParentID: String, toParentID: String) async throws {
        guard fromParentID != toParentID else { return }
        var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files/\(id)")!
        components.queryItems = [
            URLQueryItem(name: "addParents", value: toParentID),
            URLQueryItem(name: "removeParents", value: fromParentID),
            URLQueryItem(name: "fields", value: "id,name,mimeType")
        ]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
    }

    func listFiles(in folderID: String) async throws -> [DriveFile] {
        var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        components.queryItems = [
            URLQueryItem(name: "q", value: "'\(folderID)' in parents and trashed = false"),
            URLQueryItem(name: "pageSize", value: "100"),
            URLQueryItem(name: "orderBy", value: "modifiedTime desc"),
            URLQueryItem(name: "fields", value: "files(id,name,mimeType,size,modifiedTime,webViewLink,thumbnailLink)")
        ]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(DriveFileList.self, from: data).files ?? []
    }

    /// Creates a Drive resumable session and sends the file in 8 MiB chunks.
    /// If a chunk fails, the upload session is queried and the next missing byte is resumed.
    func uploadFile(from fileURL: URL, fileName: String, mimeType: String, folderID: String) async throws -> DriveFile {
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let totalBytes = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        guard totalBytes > 0 else { throw DriveSpaceError.server("File kosong atau tidak dapat dibaca.") }

        let metadata: [String: Any] = [
            "name": fileName,
            "mimeType": mimeType,
            "parents": [folderID]
        ]
        var initiate = URLRequest(url: URL(string: "https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id,name,mimeType,size,modifiedTime,webViewLink,thumbnailLink")!)
        initiate.httpMethod = "POST"
        initiate.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        initiate.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        initiate.setValue(mimeType, forHTTPHeaderField: "X-Upload-Content-Type")
        initiate.setValue(String(totalBytes), forHTTPHeaderField: "X-Upload-Content-Length")
        initiate.httpBody = try JSONSerialization.data(withJSONObject: metadata)

        let (initData, initResponse) = try await session.data(for: initiate)
        guard let http = initResponse as? HTTPURLResponse else { throw DriveSpaceError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw makeServerError(data: initData, status: http.statusCode) }
        guard let location = http.value(forHTTPHeaderField: "Location"), let uploadURL = URL(string: location) else {
            throw DriveSpaceError.missingUploadLocation
        }

        let fileHandle = try FileHandle(forReadingFrom: fileURL)
        defer { try? fileHandle.close() }
        var offset: Int64 = 0
        var retryCount = 0

        while offset < totalBytes {
            let count = Int(min(Int64(chunkSize), totalBytes - offset))
            try fileHandle.seek(toOffset: UInt64(offset))
            guard let chunk = try fileHandle.read(upToCount: count), !chunk.isEmpty else {
                throw DriveSpaceError.uploadIncomplete
            }
            let end = offset + Int64(chunk.count) - 1

            var chunkRequest = URLRequest(url: uploadURL)
            chunkRequest.httpMethod = "PUT"
            chunkRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            chunkRequest.setValue(mimeType, forHTTPHeaderField: "Content-Type")
            chunkRequest.setValue(String(chunk.count), forHTTPHeaderField: "Content-Length")
            chunkRequest.setValue("bytes \(offset)-\(end)/\(totalBytes)", forHTTPHeaderField: "Content-Range")
            chunkRequest.httpBody = chunk

            do {
                let (chunkData, chunkResponse) = try await session.data(for: chunkRequest)
                guard let chunkHTTP = chunkResponse as? HTTPURLResponse else { throw DriveSpaceError.invalidResponse }
                if chunkHTTP.statusCode == 200 || chunkHTTP.statusCode == 201 {
                    return try JSONDecoder().decode(DriveFile.self, from: chunkData)
                } else if chunkHTTP.statusCode == 308 {
                    offset = acknowledgedOffset(from: chunkHTTP) ?? (end + 1)
                    retryCount = 0
                } else {
                    throw makeServerError(data: chunkData, status: chunkHTTP.statusCode)
                }
            } catch {
                retryCount += 1
                guard retryCount <= 3 else { throw error }
                let state = try await queryUploadState(uploadURL: uploadURL, totalBytes: totalBytes)
                if let completed = state.file { return completed }
                offset = state.nextOffset
            }
        }
        throw DriveSpaceError.uploadIncomplete
    }

    func verifyUploadedFile(id: String, expectedSize: Int64) async throws -> DriveFile {
        var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files/\(id)")!
        components.queryItems = [URLQueryItem(name: "fields", value: "id,name,mimeType,size,modifiedTime,webViewLink,thumbnailLink")]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        let file = try JSONDecoder().decode(DriveFile.self, from: data)
        guard file.byteCount == expectedSize else {
            throw DriveSpaceError.server("Ukuran file di Drive tidak cocok. File asli tetap aman dan tidak dihapus.")
        }
        return file
    }

    /// Downloads a short-lived Drive thumbnail using the signed-in user's credentials.
    func downloadThumbnail(_ file: DriveFile) async throws -> Data? {
        guard let link = file.thumbnailLink, let url = URL(string: link) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw DriveSpaceError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw makeServerError(data: data, status: http.statusCode)
        }
        return data
    }

    func downloadFile(_ file: DriveFile) async throws -> URL {
        guard !file.isGoogleDocument else {
            throw DriveSpaceError.server("File Google Docs/Sheets/Slides perlu diekspor, fitur ekspor belum disertakan di versi awal.")
        }
        var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files/\(file.id)")!
        components.queryItems = [URLQueryItem(name: "alt", value: "media")]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (temporaryURL, response) = try await session.download(for: request)
        guard let http = response as? HTTPURLResponse else { throw DriveSpaceError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let data = (try? Data(contentsOf: temporaryURL)) ?? Data()
            throw makeServerError(data: data, status: http.statusCode)
        }
        let safeName = file.name.replacingOccurrences(of: "/", with: "-")
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("DriveSpace-\(UUID().uuidString)-\(safeName)")
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        return destination
    }

    func deleteFile(id: String) async throws {
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/files/\(id)")!)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw DriveSpaceError.invalidResponse }
        guard http.statusCode == 204 || (200..<300).contains(http.statusCode) else {
            throw makeServerError(data: data, status: http.statusCode)
        }
    }

    private func queryUploadState(uploadURL: URL, totalBytes: Int64) async throws -> UploadState {
        var request = URLRequest(url: uploadURL)
        request.httpMethod = "PUT"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("0", forHTTPHeaderField: "Content-Length")
        request.setValue("bytes */\(totalBytes)", forHTTPHeaderField: "Content-Range")
        request.httpBody = Data()
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw DriveSpaceError.invalidResponse }
        if http.statusCode == 200 || http.statusCode == 201 {
            return UploadState(nextOffset: totalBytes, file: try JSONDecoder().decode(DriveFile.self, from: data))
        }
        guard http.statusCode == 308 else { throw makeServerError(data: data, status: http.statusCode) }
        return UploadState(nextOffset: acknowledgedOffset(from: http) ?? 0, file: nil)
    }

    private func acknowledgedOffset(from response: HTTPURLResponse) -> Int64? {
        guard let range = response.value(forHTTPHeaderField: "Range"),
              let lastPart = range.split(separator: "-").last,
              let lastByte = Int64(lastPart) else { return nil }
        return lastByte + 1
    }

    private func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw DriveSpaceError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw makeServerError(data: data, status: http.statusCode)
        }
    }

    private func makeServerError(data: Data, status: Int) -> DriveSpaceError {
        let raw = String(data: data, encoding: .utf8) ?? ""
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = json["error"] as? [String: Any],
           let message = error["message"] as? String {
            return .server("Google Drive (HTTP \(status)): \(message)")
        }
        return .server("Google Drive mengembalikan HTTP \(status). \(raw.prefix(240))")
    }
}

private struct CreatedFolder: Decodable {
    let id: String
}

private struct UploadState {
    let nextOffset: Int64
    let file: DriveFile?
}
