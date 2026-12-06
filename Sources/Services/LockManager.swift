import Foundation
import LocalAuthentication
import SwiftUI

enum LockTimeout: String, CaseIterable, Identifiable {
    case thirtySeconds = "30"
    case oneMinute = "60"
    case fiveMinutes = "300"
    case tenMinutes = "600"
    case fifteenMinutes = "900"
    case thirtyMinutes = "1800"
    case oneHour = "3600"
    case oneDay = "86400"
    case never = "0"
    
    var id: String { rawValue }
    
    var displayName: String {
        switch self {
        case .thirtySeconds: return "30 seconds"
        case .oneMinute: return "1 minute"
        case .fiveMinutes: return "5 minutes"
        case .tenMinutes: return "10 minutes"
        case .fifteenMinutes: return "15 minutes"
        case .thirtyMinutes: return "30 minutes"
        case .oneHour: return "1 hour"
        case .oneDay: return "1 day"
        case .never: return "Never"
        }
    }
    
    var seconds: Int {
        Int(rawValue) ?? 0
    }
}

@MainActor
final class LockManager: ObservableObject {
    static let shared = LockManager()
    
    @AppStorage("lockTimeout") var lockTimeout: String = "300"
    @AppStorage("lastActivityTime") private var lastActivityTime: Double = 0
    @AppStorage("isLocked") var isLocked: Bool = true
    @AppStorage("requireBiometric") var requireBiometric: Bool = true
    
    @Published var isUnlocking = false
    
    private var activityTimer: Timer?
    
    private init() {
        updateActivity()
    }
    
    var timeoutInterval: TimeInterval {
        TimeInterval(Int(lockTimeout) ?? 300)
    }
    
    var shouldLock: Bool {
        guard lockTimeout != "0" else { return false }
        let elapsed = Date().timeIntervalSince1970 - lastActivityTime
        return elapsed > timeoutInterval
    }
    
    func updateActivity() {
        lastActivityTime = Date().timeIntervalSince1970
        if isLocked {
            isLocked = false
        }
    }
    
    func checkAndLock() {
        guard lockTimeout != "0" else { return }
        
        if shouldLock {
            isLocked = true
            Logger.shared.log("App locked due to inactivity", level: .info)
        }
    }
    
    func authenticateAndUnlock() async -> Bool {
        guard requireBiometric else {
            isLocked = false
            updateActivity()
            return true
        }
        
        let context = LAContext()
        var error: NSError?
        
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            Logger.shared.log("Biometric not available: \(error?.localizedDescription ?? "unknown")", level: .warning)
            return await authenticateWithPasscode()
        }
        
        isUnlocking = true
        defer { isUnlocking = false }
        
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "Unlock Authenticator"
            )
            
            if success {
                isLocked = false
                updateActivity()
                Logger.shared.log("App unlocked with biometric", level: .info)
            }
            return success
        } catch {
            Logger.shared.log("Biometric auth failed: \(error.localizedDescription)", level: .warning)
            return await authenticateWithPasscode()
        }
    }
    
    private func authenticateWithPasscode() async -> Bool {
        let context = LAContext()
        
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Unlock Authenticator"
            )
            
            if success {
                isLocked = false
                updateActivity()
                Logger.shared.log("App unlocked with passcode", level: .info)
            }
            return success
        } catch {
            Logger.shared.log("Passcode auth failed: \(error.localizedDescription)", level: .error)
            return false
        }
    }
    
    func lock() {
        isLocked = true
        Logger.shared.log("App manually locked", level: .info)
    }
    
    func setTimeout(_ timeout: LockTimeout) {
        lockTimeout = timeout.rawValue
        Logger.shared.log("Lock timeout set to: \(timeout.displayName)", level: .info)
    }
}