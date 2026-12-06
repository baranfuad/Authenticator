import Foundation
import Vision
import AppKit
import ImageIO

enum QRScannerError: Error, LocalizedError {
    case imageLoadFailed
    case noQRCodeFound
    case invalidFormat
    case decodingFailed(String)

    var errorDescription: String? {
        switch self {
        case .imageLoadFailed:
            return "Failed to load image file"
        case .noQRCodeFound:
            return "No QR code found"
        case .invalidFormat:
            return "QR code found but not a valid TOTP/otpauth format. Please use a QR code containing otpauth:// URL"
        case .decodingFailed(let detail):
            return "Decoding error: \(detail)"
        }
    }
}

struct ParsedAccount {
    var issuer: String
    var accountName: String
    var secret: String
    var algorithm: String
    var digits: Int
    var period: Int
}

final class QRScannerService: Sendable {
    static let shared = QRScannerService()

    private init() {}

    func scanImage(from url: URL) async throws -> [ParsedAccount] {
        guard let nsImage = NSImage(contentsOf: url),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw QRScannerError.imageLoadFailed
        }

        return try await scanQRCodes(from: cgImage)
    }

    func parseMigrationURL(_ urlString: String) throws -> [ParsedAccount] {
        guard let url = URL(string: urlString),
              url.scheme == "otpauth-migration",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems else {
            throw QRScannerError.invalidFormat
        }

        var base64String = ""
        for item in queryItems {
            if item.name == "data", let value = item.value {
                base64String = value
                break
            }
        }

        guard !base64String.isEmpty, let otpData = Data(base64Encoded: base64String) else {
            throw QRScannerError.invalidFormat
        }

        return Self.parseGoogleOTPAuthProto(otpData)
    }

    func scanQRCodes(from cgImage: CGImage) async throws -> [ParsedAccount] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectBarcodesRequest { request, error in
                    if let error = error {
                        DispatchQueue.main.async {
                            continuation.resume(throwing: QRScannerError.decodingFailed(error.localizedDescription))
                        }
                        return
                    }

                    guard let observations = request.results as? [VNBarcodeObservation] else {
                        DispatchQueue.main.async {
                            continuation.resume(throwing: QRScannerError.noQRCodeFound)
                        }
                        return
                    }

                    let qrCodes = observations.filter { $0.symbology == .qr }
                    guard !qrCodes.isEmpty else {
                        DispatchQueue.main.async {
                            continuation.resume(throwing: QRScannerError.noQRCodeFound)
                        }
                        return
                    }

                    var accounts: [ParsedAccount] = []

                    for barcode in qrCodes {
                        guard let payload = barcode.payloadStringValue else { continue }

                        Logger.shared.log("QR code detected (\(payload.hasPrefix("otpauth-migration") ? "migration" : "otpauth"))", level: .debug)

                        if let account = Self.parseOTPAuthURL(payload) {
                            Logger.shared.log("Parsed otpauth URL: \(account.issuer)", level: .info)
                            accounts.append(account)
                        } else if payload.hasPrefix("otpauth-migration://") {
                            Logger.shared.log("Detected Google migration format", level: .info)
                            if let migratedAccounts = Self.parseGoogleMigration(payload) {
                                Logger.shared.log("Parsed \(migratedAccounts.count) accounts from migration", level: .info)
                                accounts.append(contentsOf: migratedAccounts)
                            }
                        }
                    }

                    DispatchQueue.main.async {
                        if accounts.isEmpty {
                            continuation.resume(throwing: QRScannerError.invalidFormat)
                        } else {
                            continuation.resume(returning: accounts)
                        }
                    }
                }

                request.symbologies = [.qr]

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    DispatchQueue.main.async {
                        continuation.resume(throwing: QRScannerError.decodingFailed(error.localizedDescription))
                    }
                }
            }
        }
    }

    static func parseOTPAuthURL(_ urlString: String) -> ParsedAccount? {
        guard let url = URL(string: urlString),
              url.scheme == "otpauth",
              url.host == "totp" else {
            return nil
        }

        let path = url.path.dropFirst()
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []

        var issuer = ""
        var accountName = String(path)
        var secret = ""
        var algorithm = "SHA1"
        var digits = 6
        var period = 30

        for item in queryItems {
            switch item.name.lowercased() {
            case "secret":
                secret = item.value ?? ""
            case "issuer":
                issuer = item.value ?? ""
            case "algorithm":
                algorithm = item.value?.uppercased() ?? "SHA1"
            case "digits":
                digits = Int(item.value ?? "6") ?? 6
            case "period":
                period = Int(item.value ?? "30") ?? 30
            case "label":
                if issuer.isEmpty {
                    let label = item.value ?? ""
                    if label.contains(":") {
                        let parts = label.split(separator: ":", maxSplits: 1)
                        issuer = String(parts[0])
                        accountName = parts.count > 1 ? String(parts[1]) : accountName
                    } else {
                        accountName = label
                    }
                }
            default:
                break
            }
        }

        guard !secret.isEmpty else { return nil }

        Logger.shared.log("Parsed otpauth URL: \(issuer)", level: .debug)

        return ParsedAccount(
            issuer: issuer,
            accountName: accountName,
            secret: secret.uppercased(),
            algorithm: algorithm,
            digits: digits,
            period: period
        )
    }

    static func parseGoogleMigration(_ urlString: String) -> [ParsedAccount]? {
        guard let url = URL(string: urlString),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems else {
            Logger.shared.log("Migration parse failed: not a valid migration URL", level: .error)
            return nil
        }

        var base64String = ""
        for item in queryItems {
            if item.name == "data", let value = item.value {
                base64String = value
                break
            }
        }

        guard !base64String.isEmpty else {
            Logger.shared.log("Migration parse failed: no data parameter in URL", level: .error)
            return nil
        }
        
        let decodedString = base64String.removingPercentEncoding ?? base64String
        
        guard let otpData = Data(base64Encoded: decodedString) else {
            Logger.shared.log("Migration parse failed: data parameter is not valid base64", level: .error)
            return nil
        }

        return parseGoogleOTPAuthProto(otpData)
    }

    private static func parseGoogleOTPAuthProto(_ data: Data) -> [ParsedAccount] {
        var accounts: [ParsedAccount] = []


        var i = 0
        while i < data.count - 1 {
            if data[i] == 0x0a {
                let length = Int(data[i + 1])
                let blockStart = i + 2

                guard blockStart + length <= data.count else {
                    i += 1
                    continue
                }

                let block = Array(data[blockStart..<(blockStart + length)])

                var secret = ""
                var name = "Unknown"
                var issuer = ""

                var p = 0
                while p < block.count {
                    let tag = block[p]

                    if tag == 0x0a && p + 2 < block.count {
                        let sLen = Int(block[p + 1])
                        if p + 2 + sLen <= block.count {
                            let secretBytes = block[(p + 2)..<(p + 2 + sLen)]
                            secret = bytesToBase32(Data(secretBytes))
                        }
                        p += 2 + sLen
                    } else if tag == 0x12 && p + 2 < block.count {
                        let nLen = Int(block[p + 1])
                        if p + 2 + nLen <= block.count {
                            let nameData = block[(p + 2)..<(p + 2 + nLen)]
                            name = String(data: Data(nameData), encoding: .utf8) ?? "Unknown"
                        }
                        p += 2 + nLen
                    } else if tag == 0x1a && p + 2 < block.count {
                        let iLen = Int(block[p + 1])
                        if p + 2 + iLen <= block.count {
                            let issuerData = block[(p + 2)..<(p + 2 + iLen)]
                            issuer = String(data: Data(issuerData), encoding: .utf8) ?? ""
                        }
                        p += 2 + iLen
                    } else {
                        p += 1
                    }
                }

                if !secret.isEmpty {
                    Logger.shared.log("Parsed account: \(issuer.isEmpty ? "(no issuer)" : issuer)", level: .debug)
                    accounts.append(ParsedAccount(
                        issuer: issuer,
                        accountName: name,
                        secret: secret,
                        algorithm: "SHA1",
                        digits: 6,
                        period: 30
                    ))
                }

                i += 2 + length
            } else {
                i += 1
            }
        }

        return accounts
    }

    private static func bytesToBase32(_ data: Data) -> String {
        let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
        var result = ""
        var buffer: UInt64 = 0
        var bitsLeft = 0

        for byte in data {
            buffer = (buffer << 8) | UInt64(byte)
            bitsLeft += 8

            while bitsLeft >= 5 {
                bitsLeft -= 5
                let index = Int((buffer >> bitsLeft) & 0x1F)
                let charIndex = alphabet.index(alphabet.startIndex, offsetBy: index)
                result.append(alphabet[charIndex])
            }
        }

        if bitsLeft > 0 {
            let index = Int((buffer << (5 - bitsLeft)) & 0x1F)
            let charIndex = alphabet.index(alphabet.startIndex, offsetBy: index)
            result.append(alphabet[charIndex])
        }

        return result
    }
}