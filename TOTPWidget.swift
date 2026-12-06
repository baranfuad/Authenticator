import WidgetKit
import SwiftUI

struct TOTPEntry: TimelineEntry {
    let date: Date
    let accounts: [WidgetAccount]
}

struct WidgetAccount: Identifiable {
    let id: UUID
    let issuer: String
    let code: String
    let timeRemaining: Int
}

struct TOTPProvider: TimelineProvider {
    func placeholder(in context: Context) -> TOTPEntry {
        TOTPEntry(date: Date(), accounts: [
            WidgetAccount(id: UUID(), issuer: "Google", code: "123 456", timeRemaining: 15),
            WidgetAccount(id: UUID(), issuer: "GitHub", code: "789 012", timeRemaining: 15),
            WidgetAccount(id: UUID(), issuer: "Twitter", code: "345 678", timeRemaining: 15)
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (TOTPEntry) -> Void) {
        let entry = generateEntry()
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TOTPEntry>) -> Void) {
        var entries: [TOTPEntry] = []
        
        let currentDate = Date()
        for secondOffset in stride(from: 0, to: 60, by: 1) {
            let entryDate = Calendar.current.date(byAdding: .second, value: secondOffset, to: currentDate)!
            let entry = generateEntry(at: entryDate)
            entries.append(entry)
        }
        
        let timeline = Timeline(entries: entries, policy: .atEnd)
        completion(timeline)
    }
    
    private func generateEntry(at date: Date = Date()) -> TOTPEntry {
        let accountsWithSecrets = AccountStore.shared.getAllAccountsWithSecrets()
        
        let topAccounts = accountsWithSecrets.prefix(3).map { accountWithSecret -> WidgetAccount in
            let code = TOTPService.shared.generateCode(
                secret: accountWithSecret.secret,
                time: UInt64(date.timeIntervalSince1970),
                digits: accountWithSecret.account.digits,
                period: accountWithSecret.account.period
            ) ?? "------"
            
            let timeRemaining = TOTPService.shared.timeRemaining(
                period: accountWithSecret.account.period
            )
            
            return WidgetAccount(
                id: accountWithSecret.account.id,
                issuer: accountWithSecret.account.issuer.isEmpty ? 
                    accountWithSecret.account.accountName : 
                    accountWithSecret.account.issuer,
                code: code,
                timeRemaining: timeRemaining
            )
        }
        
        return TOTPEntry(date: date, accounts: Array(topAccounts))
    }
}

struct TOTPWidgetEntryView: View {
    var entry: TOTPProvider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(entry.accounts) { account in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.issuer)
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundStyle(.secondary)
                        
                        Text(formatCode(account.code))
                            .font(.system(.title3, design: .monospaced))
                            .fontWeight(.bold)
                    }
                    
                    Spacer()
                    
                    ZStack {
                        Circle()
                            .stroke(Color.gray.opacity(0.3), lineWidth: 2)
                        
                        Circle()
                            .trim(from: 0, to: CGFloat(account.timeRemaining) / 30.0)
                            .stroke(
                                account.timeRemaining <= 5 ? Color.red : Color.blue,
                                style: StrokeStyle(lineWidth: 2, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                        
                        Text("\(account.timeRemaining)")
                            .font(.caption2)
                            .fontWeight(.medium)
                    }
                    .frame(width: 24, height: 24)
                }
            }
            
            if entry.accounts.isEmpty {
                Text("No accounts")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
    }
    
    private func formatCode(_ code: String) -> String {
        let midIndex = code.index(code.startIndex, offsetBy: code.count / 2)
        return String(code[..<midIndex]) + " " + String(code[midIndex...])
    }
}

@main
struct TOTPWidgetBundle: WidgetBundle {
    var body: some Widget {
        TOTPWidget()
    }
}

struct TOTPWidget: Widget {
    let kind: String = "TOTPWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TOTPProvider()) { entry in
            TOTPWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Authenticator Codes")
        .description("View your top 3 TOTP codes.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

#Preview(as: .systemSmall) {
    TOTPWidget()
} timeline: {
    TOTPEntry(date: .now, accounts: [
        WidgetAccount(id: UUID(), issuer: "Google", code: "123456", timeRemaining: 15),
        WidgetAccount(id: UUID(), issuer: "GitHub", code: "789012", timeRemaining: 25),
        WidgetAccount(id: UUID(), issuer: "Twitter", code: "345678", timeRemaining: 5)
    ])
}