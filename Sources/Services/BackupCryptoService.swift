import Foundation
import CryptoKit
import CommonCrypto

// Password-based encryption for account backups.
// Design: PBKDF2-SHA256 (600k iterations, random 32-byte salt) derives a 256-bit key
// from the user's password; AES-256-GCM (random 12-byte nonce) provides authenticated
// encryption so any tampering is detected on import. The password is never stored and
// never travels with the file.
enum BackupCryptoService {
    enum CryptoError: Error, LocalizedError {
        case keyDerivationFailed
        case encryptionFailed
        case decryptionFailed
        case malformedFile
        case unsupportedVersion

        var errorDescription: String? {
            switch self {
            case .keyDerivationFailed: return "Could not derive a key from the password"
            case .encryptionFailed: return "Encryption failed"
            case .decryptionFailed: return "Wrong password or corrupted backup"
            case .malformedFile: return "The backup file is not in a recognized format"
            case .unsupportedVersion: return "This backup was made by an incompatible version"
            }
        }
    }

    private static let magic = "ATBK".data(using: .ascii)!   // file signature
    private static let version: UInt8 = 1
    private static let saltLength = 32
    private static let iterations: UInt32 = 600_000

    // File layout: magic(4) | version(1) | iterations(4, big-endian) | salt(32) | sealed AES-GCM box
    static func encrypt(_ plaintext: Data, password: String) throws -> Data {
        var salt = Data(count: saltLength)
        let result = salt.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, saltLength, buffer.baseAddress!)
        }
        guard result == errSecSuccess else { throw CryptoError.keyDerivationFailed }

        let key = try deriveKey(password: password, salt: salt, iterations: iterations)

        do {
            let sealed = try AES.GCM.seal(plaintext, using: key)
            guard let combined = sealed.combined else { throw CryptoError.encryptionFailed }

            var out = Data()
            out.append(magic)
            out.append(version)
            var iterBE = iterations.bigEndian
            withUnsafeBytes(of: &iterBE) { out.append(contentsOf: $0) }
            out.append(salt)
            out.append(combined)
            return out
        } catch {
            throw CryptoError.encryptionFailed
        }
    }

    static func decrypt(_ fileData: Data, password: String) throws -> Data {
        var offset = 0

        func read(_ count: Int) throws -> Data {
            guard offset + count <= fileData.count else { throw CryptoError.malformedFile }
            let slice = fileData.subdata(in: offset ..< offset + count)
            offset += count
            return slice
        }

        guard try read(magic.count) == magic else { throw CryptoError.malformedFile }
        let fileVersion = try read(1).first ?? 0
        guard fileVersion == version else { throw CryptoError.unsupportedVersion }

        let iterData = try read(4)
        let iters = iterData.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        let salt = try read(saltLength)
        let sealedData = fileData.subdata(in: offset ..< fileData.count)

        let key = try deriveKey(password: password, salt: salt, iterations: iters)

        do {
            let box = try AES.GCM.SealedBox(combined: sealedData)
            return try AES.GCM.open(box, using: key)
        } catch {
            throw CryptoError.decryptionFailed
        }
    }

    private static func deriveKey(password: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        let passwordData = Data(password.utf8)
        var derived = Data(count: 32)

        let status = derived.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                passwordData.withUnsafeBytes { passwordBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes.baseAddress!.assumingMemoryBound(to: Int8.self),
                        passwordData.count,
                        saltBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterations,
                        derivedBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        32
                    )
                }
            }
        }

        guard status == kCCSuccess else { throw CryptoError.keyDerivationFailed }
        return SymmetricKey(data: derived)
    }
}
