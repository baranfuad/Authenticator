import Foundation
import CryptoKit

enum TOTPError: Error, LocalizedError {
    case invalidSecret
    case generationFailed

    var errorDescription: String? {
        switch self {
        case .invalidSecret:
            return "Invalid secret key"
        case .generationFailed:
            return "Code generation failed"
        }
    }
}

final class TOTPService: Sendable {
    static let shared = TOTPService()

    private init() {}

    /// `date` exists so tests can check exact RFC 6238 codes; the app always uses the current time.
    func generateCode(secret: String, digits: Int = 6, period: Int = 30, algorithm: String = "SHA1", at date: Date = Date()) -> String? {
        do {
            return try generateCodeSafe(secret: secret, digits: digits, period: period, algorithm: algorithm, date: date)
        } catch {
            Logger.shared.log("TOTP error: \(error.localizedDescription)", level: .error)
            return nil
        }
    }

    private func generateCodeSafe(secret: String, digits: Int, period: Int, algorithm: String, date: Date) throws -> String {
        guard let secretData = base32Decode(secret), !secretData.isEmpty else {
            throw TOTPError.invalidSecret
        }

        let time = date.timeIntervalSince1970
        guard time > 0 else {
            throw TOTPError.generationFailed
        }

        let counter = UInt64(time) / UInt64(period)

        var counterBE = counter.bigEndian
        let counterData = Data(bytes: &counterBE, count: 8)

        let hash: Data
        switch algorithm.uppercased() {
        case "SHA256":
            let key = SymmetricKey(data: secretData)
            let auth = HMAC<SHA256>.authenticationCode(for: counterData, using: key)
            hash = Data(auth)
        case "SHA512":
            let key = SymmetricKey(data: secretData)
            let auth = HMAC<SHA512>.authenticationCode(for: counterData, using: key)
            hash = Data(auth)
        default:
            let key = SymmetricKey(data: secretData)
            let auth = HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: key)
            hash = Data(auth)
        }

        guard hash.count >= 20 else {
            throw TOTPError.generationFailed
        }

        guard let lastByte = hash.last else {
            throw TOTPError.generationFailed
        }

        let offset = Int(lastByte & 0x0F)

        guard offset + 4 <= hash.count else {
            throw TOTPError.generationFailed
        }

        let truncated = hash.subdata(in: offset..<offset+4)
        guard truncated.count == 4 else {
            throw TOTPError.generationFailed
        }

        let b1 = UInt32(truncated[0]) << 24
        let b2 = UInt32(truncated[1]) << 16
        let b3 = UInt32(truncated[2]) << 8
        let b4 = UInt32(truncated[3])

        let number = (b1 | b2 | b3 | b4) & 0x7FFFFFFF

        let otp = number % UInt32(pow(10.0, Double(digits)))

        return String(format: "%0\(digits)d", otp)
    }

    func timeRemaining(period: Int = 30) -> Int {
        let time = Int(Date().timeIntervalSince1970)
        return period - (time % period)
    }

    private func base32Decode(_ string: String) -> Data? {
        guard !string.isEmpty else { return nil }

        let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
        let uppercased = string.uppercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "=", with: "")

        var buffer: UInt64 = 0
        var bitsLeft = 0
        var result = [UInt8]()

        for char in uppercased {
            guard let index = alphabet.firstIndex(of: char) else {
                // Invalid base32 character: fail instead of silently skipping, which
                // would otherwise decode a corrupt secret into a wrong-but-plausible code.
                return nil
            }
            let value = UInt64(alphabet.distance(from: alphabet.startIndex, to: index))
            buffer = (buffer << 5) | value
            bitsLeft += 5

            while bitsLeft >= 8 {
                bitsLeft -= 8
                let byte = UInt8((buffer >> bitsLeft) & 0xFF)
                result.append(byte)
            }
        }

        return result.isEmpty ? nil : Data(result)
    }
}