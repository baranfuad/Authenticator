import Foundation

enum AccountError: Error, LocalizedError {
    case alreadyExists(duplicates: [String])
    case invalidSecret
    
    var errorDescription: String? {
        switch self {
        case .alreadyExists(let duplicates):
            if duplicates.isEmpty {
                return "This account already exists"
            }
            return "Duplicate accounts:\n" + duplicates.map { "• \($0)" }.joined(separator: "\n")
        case .invalidSecret:
            return "Invalid secret key"
        }
    }
}

struct Account: Identifiable, Codable, Equatable {
    let id: UUID
    var issuer: String
    var accountName: String
    var algorithm: String
    var digits: Int
    var period: Int
    var createdAt: Date

    init(
        id: UUID = UUID(),
        issuer: String,
        accountName: String,
        algorithm: String = "SHA1",
        digits: Int = 6,
        period: Int = 30,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.issuer = issuer
        self.accountName = accountName
        self.algorithm = algorithm
        self.digits = digits
        self.period = period
        self.createdAt = createdAt
    }

    static func fromParsedAccount(_ parsed: ParsedAccount) -> Account {
        Account(
            issuer: parsed.issuer,
            accountName: parsed.accountName,
            algorithm: parsed.algorithm,
            digits: parsed.digits,
            period: parsed.period
        )
    }
}

struct AccountWithSecret: Identifiable {
    let account: Account
    let secret: String

    var id: UUID { account.id }
}