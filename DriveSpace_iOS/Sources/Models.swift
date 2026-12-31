import Foundation

struct DriveQuotaResponse: Decodable {
    let storageQuota: StorageQuota?
    let user: DriveUser?
}

struct StorageQuota: Decodable {
    let limit: String?
    let usage: String?
    let usageInDrive: String?

    var usedBytes: Int64 { Int64(usage ?? usageInDrive ?? "0") ?? 0 }
    var limitBytes: Int64? { limit.flatMap(Int64.init) }
    var driveUsedBytes: Int64 { Int64(usageInDrive ?? "0") ?? 0 }
}

struct DriveUser: Decodable {
    let displayName: String?
    let emailAddress: String?
}

struct DriveFile: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let mimeType: String?
    let size: String?
    let modifiedTime: String?
    let webViewLink: String?
    let thumbnailLink: String?

    var byteCount: Int64 { Int64(size ?? "0") ?? 0 }
    var isFolder: Bool { mimeType == "application/vnd.google-apps.folder" }
    var isGoogleDocument: Bool { !isFolder && (mimeType?.hasPrefix("application/vnd.google-apps.") ?? false) }
}

struct DriveFileList: Decodable {
    let files: [DriveFile]?
}

enum BackupDestination: String, CaseIterable, Identifiable {
    case googleDrive
    case iCloudDrive

    var id: String { rawValue }
    var title: String {
        switch self {
        case .googleDrive: return "Google Drive"
        case .iCloudDrive: return "iCloud Drive"
        }
    }
}

struct ICloudDriveFile: Identifiable, Sendable {
    let url: URL
    let name: String
    let byteCount: Int64
    let isUploaded: Bool
    let isDirectory: Bool

    var id: String { url.path }
}

struct PickedMedia: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let mimeType: String
    let assetIdentifier: String?
}

enum DriveSpaceError: LocalizedError {
    case notConfigured
    case notSignedIn
    case noPresenter
    case invalidResponse
    case missingUploadLocation
    case uploadIncomplete
    case fileNotFound
    case photosPermissionDenied
    case noPhotosFound
    case iCloudUnavailable
    case iCloudDownloadPending
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Konfigurasi OAuth Google belum valid. Periksa GIDClientID dan CFBundleURLSchemes di DriveSpace_iOS/project.yml, lalu build ulang aplikasi."
        case .notSignedIn:
            return "Silakan masuk dengan akun Google terlebih dahulu."
        case .noPresenter:
            return "Layar autentikasi tidak dapat dibuka. Tutup lalu buka kembali aplikasi."
        case .invalidResponse:
            return "Respons server tidak dapat dibaca. Periksa koneksi internet dan coba lagi."
        case .missingUploadLocation:
            return "Google Drive tidak memberikan alamat sesi upload."
        case .uploadIncomplete:
            return "Upload belum selesai. File asli tidak dihapus. Coba upload kembali."
        case .fileNotFound:
            return "File tidak ditemukan di Google Drive."
        case .photosPermissionDenied:
            return "Izin Foto ditolak atau akses ke foto yang dipilih tidak tersedia. Tidak ada foto yang dihapus."
        case .noPhotosFound:
            return "Foto asli tidak ditemukan di Perpustakaan Foto. Tidak ada file yang dihapus."
        case .iCloudUnavailable:
            return "iCloud Drive belum tersedia. Pastikan iPhone masuk ke Apple Account, iCloud Drive aktif, dan build aplikasi ditandatangani dengan entitlement iCloud Documents yang sah."
        case .iCloudDownloadPending:
            return "File masih disiapkan oleh iCloud. Periksa koneksi internet, lalu coba unduh kembali."
        case .server(let message):
            return message
        }
    }
}

extension Int64 {
    var driveSpaceFormatted: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
