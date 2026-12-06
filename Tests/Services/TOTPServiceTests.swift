import XCTest

final class TOTPServiceTests: XCTestCase {
    var totpService: TOTPService!

    override func setUp() {
        super.setUp()
        totpService = TOTPService.shared
    }

    override func tearDown() {
        totpService = nil
        super.tearDown()
    }

    func testGenerateCode_WithValidSecret_Returns6DigitCode() {
        let secret = "MZXW6YTBMF2H"
        let code = totpService.generateCode(secret: secret)

        XCTAssertNotNil(code)
        XCTAssertEqual(code?.count, 6)
    }

    func testGenerateCode_WithSHA1_DefaultAlgorithm() {
        let secret = "MZXW6YTBMF2H"
        let code = totpService.generateCode(secret: secret, algorithm: "SHA1")

        XCTAssertNotNil(code)
        XCTAssertEqual(code?.count, 6)
    }

    func testGenerateCode_WithSHA256_Algorithm() {
        let secret = "MZXW6YTBMF2H"
        let code = totpService.generateCode(secret: secret, algorithm: "SHA256")

        XCTAssertNotNil(code)
        XCTAssertEqual(code?.count, 6)
    }

    func testGenerateCode_WithSHA512_Algorithm() {
        let secret = "MZXW6YTBMF2H"
        let code = totpService.generateCode(secret: secret, algorithm: "SHA512")

        XCTAssertNotNil(code)
        XCTAssertEqual(code?.count, 6)
    }

    func testGenerateCode_With8Digits_Returns8Digits() {
        let secret = "MZXW6YTBMF2H"
        let code = totpService.generateCode(secret: secret, digits: 8)

        XCTAssertNotNil(code)
        XCTAssertEqual(code?.count, 8)
    }

    func testGenerateCode_WithInvalidSecret_ReturnsNil() {
        // Contains '9' and '1', which are not in the base32 alphabet (A-Z, 2-7).
        // An invalid secret must return nil rather than silently decoding a wrong code.
        let secret = "INVALID99999999"
        let code = totpService.generateCode(secret: secret)

        XCTAssertNil(code)
    }

    func testGenerateCode_WithTrulyInvalidSecret_ReturnsNil() {
        let secret = "@#$%^&*()"
        let code = totpService.generateCode(secret: secret)

        XCTAssertNil(code)
    }

    func testGenerateCode_WithEmptySecret_ReturnsNilOrEmpty() {
        let code = totpService.generateCode(secret: "")

        XCTAssertTrue(code == nil || code?.isEmpty == true, "Empty secret should produce nil or empty code, got: \(code ?? "nil")")
    }

    func testTimeRemaining_ReturnsValueBetween0And30() {
        let time = totpService.timeRemaining(period: 30)

        XCTAssertGreaterThanOrEqual(time, 0)
        XCTAssertLessThan(time, 30)
    }

    func testTimeRemaining_WithCustomPeriod() {
        let time = totpService.timeRemaining(period: 60)

        XCTAssertGreaterThanOrEqual(time, 0)
        XCTAssertLessThan(time, 60)
    }

    func testGenerateCode_ProducesConsistentResults() {
        let secret = "MZXW6YTBMF2H"

        let code1 = totpService.generateCode(secret: secret)
        let code2 = totpService.generateCode(secret: secret)

        XCTAssertEqual(code1, code2)
    }

    func testBase32Decode_LongSecret() {
        let secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        let code = totpService.generateCode(secret: secret)

        XCTAssertNotNil(code)
        XCTAssertEqual(code?.count, 6)
        let digits = Int(code ?? "0") ?? 0
        XCTAssertGreaterThan(digits, 0)
    }

    func testBase32Decode_ShortSecret() {
        let secret = "JBSWY3DPEHPK3PXP"
        let code = totpService.generateCode(secret: secret)

        XCTAssertNotNil(code)
        XCTAssertEqual(code?.count, 6)
        let digits = Int(code ?? "0") ?? 0
        XCTAssertGreaterThan(digits, 0)
    }

    func testGenerateCode_WithWhitespaceInSecret() {
        let secret = "MZXW 6YT BMF2H"
        let code = totpService.generateCode(secret: secret)

        XCTAssertNotNil(code)
        XCTAssertEqual(code?.count, 6)
    }

    func testGenerateCode_WithPadding() {
        let secret = "MZXW6YTBMF2H===="
        let code = totpService.generateCode(secret: secret)

        XCTAssertNotNil(code)
        XCTAssertEqual(code?.count, 6)
    }

    func testTimeRemaining_CalculatesCorrectly() {
        let period = 30
        let time = Int(Date().timeIntervalSince1970)
        let expected = period - (time % period)
        let actual = totpService.timeRemaining(period: period)

        XCTAssertEqual(actual, expected)
    }

    func testGenerateCode_DifferentSecrets_ProduceDifferentCodes() {
        let secret1 = "MZXW6YTBMF2H"
        let secret2 = "JBSWY3DPEHPK3PXP"

        let code1 = totpService.generateCode(secret: secret1)
        let code2 = totpService.generateCode(secret: secret2)

        XCTAssertNotEqual(code1, code2)
    }

    func testGenerateCode_UppercaseSecret() {
        let secret = "mzxw6ytbmf2h"
        let code = totpService.generateCode(secret: secret)

        XCTAssertNotNil(code)
    }

    func testGenerateCode_LowercaseSecret() {
        let secret = "MZXW6YTBMF2H"
        let code = totpService.generateCode(secret: secret)

        XCTAssertNotNil(code)
    }

    func testTimeRemaining_NeverReturns30() {
        for _ in 0..<60 {
            let time = totpService.timeRemaining(period: 30)
            XCTAssertLessThan(time, 30)
        }
    }
}