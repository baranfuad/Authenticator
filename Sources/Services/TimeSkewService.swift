import Foundation

// Detects system-clock drift. TOTP codes are time-based, so if the Mac's clock is
// off by more than a few seconds the generated codes will not match the server's.
// This checks local time against a trusted server's HTTP Date header and reports
// the drift so the UI can warn the user (it never changes the system clock).
@MainActor
final class TimeSkewService: ObservableObject {
    static let shared = TimeSkewService()

    // Drift in seconds beyond which codes are likely to fail (half a TOTP step).
    private let warningThreshold: TimeInterval = 15

    @Published private(set) var driftSeconds: TimeInterval = 0
    @Published private(set) var isSignificant = false
    @Published private(set) var lastChecked: Date?

    private init() {}

    func check() async {
        guard let serverDate = await fetchServerDate() else { return }
        let drift = Date().timeIntervalSince(serverDate)
        driftSeconds = drift
        isSignificant = abs(drift) > warningThreshold
        lastChecked = Date()
        if isSignificant {
            Logger.shared.log("System clock drift detected: \(Int(drift))s", level: .warning)
        }
    }

    // Reads the Date header from a lightweight HTTPS HEAD request. Second-level
    // accuracy is enough to catch the minute-scale drift that breaks TOTP.
    private func fetchServerDate() async -> Date? {
        guard let url = URL(string: "https://www.google.com") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 5
        request.cachePolicy = .reloadIgnoringLocalCacheData

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  let dateString = http.value(forHTTPHeaderField: "Date") else {
                return nil
            }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "GMT")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            return formatter.date(from: dateString)
        } catch {
            Logger.shared.log("Time-skew check failed: \(error.localizedDescription)", level: .debug)
            return nil
        }
    }
}
