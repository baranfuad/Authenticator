import XCTest

final class KeychainServiceTests: XCTestCase {
    var keychainService: KeychainService!
    let testKey = "com.baranfuad.authenticator.test.key"

    override func setUp() {
        super.setUp()
        keychainService = KeychainService.shared
    }

    override func tearDown() {
        try? keychainService.delete(forKey: testKey)
        super.tearDown()
    }

    func testSaveAndLoadData() throws {
        let testData = "TestData".data(using: .utf8)!

        try keychainService.save(data: testData, forKey: testKey)
        let loadedData = try keychainService.load(forKey: testKey)

        XCTAssertEqual(loadedData, testData)
    }

    func testSaveAndLoadString() throws {
        let testString = "TestSecret123"

        try keychainService.saveString(testString, forKey: testKey)
        let loadedString = try keychainService.loadString(forKey: testKey)

        XCTAssertEqual(loadedString, testString)
    }

    func testUpdateData() throws {
        let originalData = "Original".data(using: .utf8)!
        let updatedData = "Updated".data(using: .utf8)!

        try keychainService.save(data: originalData, forKey: testKey)
        try keychainService.save(data: updatedData, forKey: testKey)

        let loadedData = try keychainService.load(forKey: testKey)

        XCTAssertEqual(loadedData, updatedData)
    }

    func testDeleteData() throws {
        let testData = "TestData".data(using: .utf8)!

        try keychainService.save(data: testData, forKey: testKey)
        try keychainService.delete(forKey: testKey)

        XCTAssertThrowsError(try keychainService.load(forKey: testKey)) { error in
            XCTAssertTrue(error is KeychainError)
        }
    }

    func testLoadNonExistentKey_ThrowsError() {
        XCTAssertThrowsError(try keychainService.load(forKey: "nonexistent.key")) { error in
            guard let keychainError = error as? KeychainError else {
                XCTFail("Expected KeychainError")
                return
            }
            switch keychainError {
            case .itemNotFound:
                break
            default:
                XCTFail("Expected itemNotFound")
            }
        }
    }

    func testSaveStringWithSpecialCharacters() throws {
        let testString = "Special!@#$%^&*()Chars"

        try keychainService.saveString(testString, forKey: testKey)
        let loadedString = try keychainService.loadString(forKey: testKey)

        XCTAssertEqual(loadedString, testString)
    }

    func testSaveStringWithUnicode() throws {
        let testString = "Turkce: şığüç Türkçe"

        try keychainService.saveString(testString, forKey: testKey)
        let loadedString = try keychainService.loadString(forKey: testKey)

        XCTAssertEqual(loadedString, testString)
    }
}