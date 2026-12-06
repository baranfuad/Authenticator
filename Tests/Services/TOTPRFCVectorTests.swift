import XCTest

/// Exact-code tests against RFC 6238 Appendix B. The older TOTP tests only check code length, so a
/// byte-order bug (counter not big-endian) would pass them; these fail on any such regression.
final class TOTPRFCVectorTests: XCTestCase {
    private let totp = TOTPService.shared

    private let sha1Key = testBase32(Data("12345678901234567890".utf8))
    private let sha256Key = testBase32(Data("12345678901234567890123456789012".utf8))
    private let sha512Key = testBase32(Data("1234567890123456789012345678901234567890123456789012345678901234".utf8))

    private let times: [TimeInterval] = [59, 1_111_111_109, 1_111_111_111, 1_234_567_890, 2_000_000_000, 20_000_000_000]

    private func assertVectors(key: String, algorithm: String, expected: [String], file: StaticString = #filePath, line: UInt = #line) {
        for (time, code) in zip(times, expected) {
            let generated = totp.generateCode(secret: key, digits: 8, period: 30, algorithm: algorithm,
                                              at: Date(timeIntervalSince1970: time))
            XCTAssertEqual(generated, code, "\(algorithm) at T=\(Int(time))", file: file, line: line)
        }
    }

    func testRFC6238_SHA1() {
        assertVectors(key: sha1Key, algorithm: "SHA1",
                      expected: ["94287082", "07081804", "14050471", "89005924", "69279037", "65353130"])
    }

    func testRFC6238_SHA256() {
        assertVectors(key: sha256Key, algorithm: "SHA256",
                      expected: ["46119246", "68084774", "67062674", "91819424", "90698825", "77737706"])
    }

    func testRFC6238_SHA512() {
        assertVectors(key: sha512Key, algorithm: "SHA512",
                      expected: ["90693936", "25091201", "99943326", "93441116", "38618901", "47863826"])
    }

    /// RFC 4226 Appendix D (HOTP counters 1...9 == TOTP with period 1 at T=counter), 6 digits.
    /// Counter 0 is skipped: the app rejects T=0 as an invalid clock.
    func testRFC4226_SixDigitTruncation() {
        let expected = ["287082", "359152", "969429", "338314",
                        "254676", "287922", "162583", "399871", "520489"]
        for (index, code) in expected.enumerated() {
            let counter = index + 1
            let generated = totp.generateCode(secret: sha1Key, digits: 6, period: 1, algorithm: "SHA1",
                                              at: Date(timeIntervalSince1970: TimeInterval(counter)))
            XCTAssertEqual(generated, code, "counter \(counter)")
        }
    }

    func testSameWindowSameCode_NextWindowDifferentCode() {
        let a = totp.generateCode(secret: sha1Key, at: Date(timeIntervalSince1970: 60))
        let b = totp.generateCode(secret: sha1Key, at: Date(timeIntervalSince1970: 89))
        let c = totp.generateCode(secret: sha1Key, at: Date(timeIntervalSince1970: 90))
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
    }
}
