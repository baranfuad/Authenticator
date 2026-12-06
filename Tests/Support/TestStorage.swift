import Foundation

/// In-memory stand-in for the Keychain blob, with failure injection.
/// Shared by reference so a "restarted" store (new instance) sees the same bytes.
final class InMemorySecretsStorage: SecretsStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var blob: Data?
    private(set) var writeCount = 0

    var failReads = false
    var failWrites = false
    /// Writes succeed until `writeCount` reaches this value, then fail.
    var failAfterWrites: Int?
    /// After the first successful write, reads return different content (simulates a bad read-back).
    var mismatchAfterWrite = false

    init(initial: Data? = nil) { blob = initial }

    var currentBlob: Data? {
        lock.lock(); defer { lock.unlock() }
        return blob
    }

    func read() throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        if failReads { throw SecretsStoreError.storageUnavailable("injected read failure") }
        if mismatchAfterWrite && writeCount > 0 { return Data(#"{"version":1,"accounts":[],"secrets":{"other":"AAAA"}}"#.utf8) }
        return blob
    }

    func write(_ data: Data) throws {
        lock.lock(); defer { lock.unlock() }
        if failWrites || (failAfterWrites.map { writeCount >= $0 } ?? false) {
            throw SecretsStoreError.storageUnavailable("injected write failure")
        }
        blob = data
        writeCount += 1
    }

    /// Secrets map inside the stored vault (nil if nothing stored / unreadable).
    func decoded() -> [String: String]? { vault()?.secrets }

    func vault() -> Vault? {
        guard let data = currentBlob else { return nil }
        return try? JSONDecoder().decode(Vault.self, from: data)
    }
}

/// A fresh, empty UserDefaults suite per test; removed again in `tearDown`.
func makeIsolatedDefaults(_ name: String = UUID().uuidString) -> (UserDefaults, String) {
    let suite = "com.baranfuad.authenticator.tests.\(name)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return (defaults, suite)
}

/// RFC 4648 base32 encoder used to build test inputs independently of the app's code.
func testBase32(_ data: Data) -> String {
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    var out = ""
    var buffer: UInt64 = 0
    var bits = 0
    for byte in data {
        buffer = (buffer << 8) | UInt64(byte)
        bits += 8
        while bits >= 5 {
            bits -= 5
            out.append(alphabet[Int((buffer >> UInt64(bits)) & 31)])
        }
    }
    if bits > 0 { out.append(alphabet[Int((buffer << UInt64(5 - bits)) & 31)]) }
    return out
}

/// Builds a Google Authenticator `otpauth-migration://offline?data=...` URL from fake accounts,
/// following the published protobuf layout (MigrationPayload / OtpParameters).
struct FakeOtp {
    var secret: Data
    var name: String
    var issuer: String
}

func makeMigrationURL(_ accounts: [FakeOtp], batchSize: Int = 1, batchIndex: Int = 0) -> String {
    func varint(_ value: Int) -> [UInt8] {
        var v = UInt64(value); var out: [UInt8] = []
        repeat {
            var byte = UInt8(v & 0x7f); v >>= 7
            if v != 0 { byte |= 0x80 }
            out.append(byte)
        } while v != 0
        return out
    }
    func bytesField(_ field: Int, _ bytes: [UInt8]) -> [UInt8] { [UInt8(field << 3 | 2)] + varint(bytes.count) + bytes }
    func intField(_ field: Int, _ value: Int) -> [UInt8] { [UInt8(field << 3)] + varint(value) }

    var payload: [UInt8] = []
    for account in accounts {
        var otp: [UInt8] = []
        otp += bytesField(1, [UInt8](account.secret))
        otp += bytesField(2, [UInt8](account.name.utf8))
        otp += bytesField(3, [UInt8](account.issuer.utf8))
        otp += intField(4, 1)   // ALGORITHM_SHA1
        otp += intField(5, 1)   // DIGIT_COUNT_SIX
        otp += intField(6, 2)   // OTP_TYPE_TOTP
        payload += bytesField(1, otp)
    }
    payload += intField(2, 1)            // version
    payload += intField(3, batchSize)
    payload += intField(4, batchIndex)
    payload += intField(5, 123_456_789)  // batch_id

    let base64 = Data(payload).base64EncodedString()
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    let encoded = base64.addingPercentEncoding(withAllowedCharacters: allowed)!
    return "otpauth-migration://offline?data=\(encoded)"
}

/// Deterministic pseudo-random generator so stress tests are reproducible.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

func randomSecretData(_ count: Int, using rng: inout SeededGenerator) -> Data {
    Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &rng) })
}
