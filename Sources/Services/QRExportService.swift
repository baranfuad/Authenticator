import Foundation
import AppKit
import CoreImage.CIFilterBuiltins

struct BackupData: Codable {
    let version: String = "1.0"
    let exportDate: Date
    let accounts: [BackupAccount]
}

struct BackupAccount: Codable {
    let issuer: String
    let accountName: String
    let secret: String
    let algorithm: String
    let digits: Int
    let period: Int
}

/// Result of an import run, shown to the user as "X added, Y already existed, Z failed".
struct ImportSummary: Equatable {
    var added = 0
    var duplicates = 0
    var failed = 0
    var processed: Int { added + duplicates + failed }

    var text: String {
        "\(added) added, \(duplicates) already existed, \(failed) failed"
    }
}

@MainActor
final class QRExportService: Sendable {
    static let shared = QRExportService()
    
    private init() {}
    
    func generateQRImage(from urlString: String, size: CGFloat = 300) -> NSImage? {
        guard let data = urlString.data(using: .utf8) else { return nil }
        
        let filter = CIFilter.qrCodeGenerator()
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("H", forKey: "inputCorrectionLevel")
        
        guard let outputImage = filter.outputImage else { return nil }
        
        let scaleX = size / outputImage.extent.width
        let scaleY = size / outputImage.extent.height
        let scaledImage = outputImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaledImage, from: scaledImage.extent) else { return nil }
        
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }
    
    func saveQRImage(_ image: NSImage, filename: String) -> URL? {
        guard let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }
        
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.png]
        savePanel.nameFieldStringValue = filename
        
        guard savePanel.runModal() == .OK, let url = savePanel.url else {
            return nil
        }
        
        do {
            try pngData.write(to: url)
            return url
        } catch {
            Logger.shared.log("Failed to save QR image: \(error.localizedDescription)", level: .error)
            return nil
        }
    }
    
    func generateOTPAuthURL(for account: ParsedAccount) -> String {
        var components = URLComponents()
        components.scheme = "otpauth"
        components.host = "totp"
        
        let label = account.issuer.isEmpty ? account.accountName : "\(account.issuer):\(account.accountName)"
        components.path = "/\(label)"
        
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "secret", value: account.secret)
        ]
        
        if !account.issuer.isEmpty {
            queryItems.append(URLQueryItem(name: "issuer", value: account.issuer))
        }
        
        if account.algorithm != "SHA1" {
            queryItems.append(URLQueryItem(name: "algorithm", value: account.algorithm))
        }
        
        if account.digits != 6 {
            queryItems.append(URLQueryItem(name: "digits", value: String(account.digits)))
        }
        
        if account.period != 30 {
            queryItems.append(URLQueryItem(name: "period", value: String(account.period)))
        }
        
        components.queryItems = queryItems
        return components.url?.absoluteString ?? ""
    }
    
    func exportAllAccounts() -> Data? {
        let accounts = AccountStore.shared.accounts
        var backupAccounts: [BackupAccount] = []
        
        for account in accounts {
            if let secret = SecretsStore.shared.getSecret(for: account.id.uuidString) {
                backupAccounts.append(BackupAccount(
                    issuer: account.issuer,
                    accountName: account.accountName,
                    secret: secret,
                    algorithm: account.algorithm,
                    digits: account.digits,
                    period: account.period
                ))
            }
        }
        
        let backup = BackupData(exportDate: Date(), accounts: backupAccounts)
        
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601
        
        return try? encoder.encode(backup)
    }
    
    func saveBackup() -> URL? {
        guard let data = exportAllAccounts() else { return nil }
        guard !AccountStore.shared.accounts.isEmpty else {
            Logger.shared.log("Backup export skipped: no accounts", level: .info)
            return nil
        }

        guard let password = promptPassword(
            title: "Encrypt Backup",
            message: "Choose a password to encrypt this backup. You will need it to restore. It is not stored anywhere.",
            confirm: true
        ) else {
            return nil
        }

        let encrypted: Data
        do {
            encrypted = try BackupCryptoService.encrypt(data, password: password)
        } catch {
            Logger.shared.log("Backup encryption failed: \(error.localizedDescription)", level: .error)
            return nil
        }

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.data]
        savePanel.nameFieldStringValue = "Authenticator_Backup_\(dateString()).atbk"

        guard savePanel.runModal() == .OK, let url = savePanel.url else {
            return nil
        }

        do {
            try encrypted.write(to: url)
            Logger.shared.log("Encrypted backup exported to: \(url.lastPathComponent)", level: .info)
            return url
        } catch {
            Logger.shared.log("Backup export failed: \(error.localizedDescription)", level: .error)
            return nil
        }
    }

    // Restores accounts from an encrypted .atbk backup. Returns the number imported.
    func restoreBackup() -> Int {
        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [.data]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false

        guard openPanel.runModal() == .OK, let url = openPanel.url else {
            return 0
        }

        let fileData: Data
        do {
            fileData = try Data(contentsOf: url)
        } catch {
            Logger.shared.log("Backup read failed: \(error.localizedDescription)", level: .error)
            return 0
        }

        guard let password = promptPassword(
            title: "Restore Backup",
            message: "Enter the password used to encrypt this backup.",
            confirm: false
        ) else {
            return 0
        }

        let decrypted: Data
        do {
            decrypted = try BackupCryptoService.decrypt(fileData, password: password)
        } catch {
            showError(error.localizedDescription)
            Logger.shared.log("Backup decryption failed", level: .error)
            return 0
        }

        let backup: BackupData
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            backup = try decoder.decode(BackupData.self, from: decrypted)
        } catch {
            showError("The backup contents could not be read.")
            Logger.shared.log("Backup decode failed: \(error.localizedDescription)", level: .error)
            return 0
        }

        var imported = 0
        for entry in backup.accounts {
            let parsed = ParsedAccount(
                issuer: entry.issuer,
                accountName: entry.accountName,
                secret: entry.secret,
                algorithm: entry.algorithm,
                digits: entry.digits,
                period: entry.period
            )
            do {
                try AccountStore.shared.addAccount(parsed, secret: parsed.secret)
                imported += 1
            } catch {
                Logger.shared.log("Restore skipped one account: \(error.localizedDescription)", level: .error)
            }
        }

        Logger.shared.log("Restored \(imported) account(s) from backup", level: .info)
        return imported
    }

    // Password entry via a secure field. When confirm is true, requires the two entries to match.
    private func promptPassword(title: String, message: String, confirm: Bool) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")

        let field = NSSecureTextField(frame: NSRect(x: 0, y: 28, width: 240, height: 24))
        field.placeholderString = "Password"

        if confirm {
            let confirmField = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            confirmField.placeholderString = "Confirm password"
            let stack = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 52))
            stack.addSubview(field)
            stack.addSubview(confirmField)
            alert.accessoryView = stack

            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            let pw = field.stringValue
            guard !pw.isEmpty else {
                showError("Password cannot be empty.")
                return nil
            }
            guard pw == confirmField.stringValue else {
                showError("Passwords do not match.")
                return nil
            }
            return pw
        } else {
            alert.accessoryView = field
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            let pw = field.stringValue
            return pw.isEmpty ? nil : pw
        }
    }

    private func showError(_ text: String) {
        let alert = NSAlert()
        alert.messageText = "Backup Error"
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func dateString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        return formatter.string(from: Date())
    }

    /// Adds one account. An account that already exists is skipped and counted, not fatal,
    /// so one duplicate can no longer silently stop the rest of an import.
    func importAccount(_ parsed: ParsedAccount, into summary: inout ImportSummary) {
        do {
            try AccountStore.shared.addAccount(parsed, secret: parsed.secret)
            summary.added += 1
        } catch AccountError.alreadyExists {
            summary.duplicates += 1
        } catch {
            summary.failed += 1
            Logger.shared.log("Import failed for one account: \(error.localizedDescription)", level: .error)
        }
    }

    // Imports accounts from a pasted otpauth:// or otpauth-migration:// URL.
    // Duplicates are skipped and counted; throws only on parse/validation errors.
    func importFromURL(_ urlString: String) throws -> ImportSummary {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              url.scheme == "otpauth" || url.scheme == "otpauth-migration" else {
            throw ImportError.invalidURL
        }

        if url.scheme == "otpauth-migration" {
            let accounts = try QRScannerService.shared.parseMigrationURL(trimmed)
            var summary = ImportSummary()
            for account in accounts {
                importAccount(account, into: &summary)
            }
            return summary
        }

        guard let parsed = QRScannerService.parseOTPAuthURL(trimmed) else {
            throw ImportError.noSecret
        }
        var summary = ImportSummary()
        importAccount(parsed, into: &summary)
        return summary
    }

    // Reads the accounts contained in a QR-code image file (does not add them).
    func accountsInImage(url: URL) async throws -> [ParsedAccount] {
        try await QRScannerService.shared.scanImage(from: url)
    }

    enum ImportError: Error, LocalizedError {
        case invalidURL
        case noSecret

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Not a valid otpauth:// or otpauth-migration:// URL"
            case .noSecret: return "No secret found in the URL"
            }
        }
    }
}