import Foundation

enum AppConfig {
    /// Read the OAuth Client ID from the final app bundle.
    /// XcodeGen generates this value from project.yml.
    static var googleClientID: String {
        Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String ?? ""
    }

    static var isGoogleOAuthConfigured: Bool {
        let clientID = googleClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        return !clientID.isEmpty
            && !clientID.contains("REPLACE_WITH")
            && clientID.hasSuffix(".apps.googleusercontent.com")
    }

    static let iCloudContainerIdentifier = "iCloud.com.rubawaluyoj.drivespace"
    static let driveScope = "https://www.googleapis.com/auth/drive.file"
    static let appFolderName = "DriveSpace Backup"
}
