import Foundation

final class Logger: @unchecked Sendable {
    static let shared = Logger()
    
    let logDirectory: URL
    private let dateFormatter: DateFormatter
    private let fileManager = FileManager.default
    private var currentLogFile: URL?
    private var currentErrorLogFile: URL?
    private let queue = DispatchQueue(label: "com.baranfuad.authenticator.logger")
    
    private init() {
        if NSClassFromString("XCTestCase") != nil {
            // Test runs must not mix their (fake) events into the app's real log history.
            logDirectory = fileManager.temporaryDirectory.appendingPathComponent("AuthenticatorTests/log", isDirectory: true)
        } else {
            let executablePath = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!.deletingLastPathComponent()
            logDirectory = executablePath.appendingPathComponent("Authenticator/log", isDirectory: true)
        }
        
        dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HH"
        
        createLogDirectoryIfNeeded()
        cleanupOldLogs()
    }
    
    /// Waits until every queued log line has been written (used by tests).
    func flush() {
        queue.sync {}
    }

    private func createLogDirectoryIfNeeded() {
        if !fileManager.fileExists(atPath: logDirectory.path) {
            try? fileManager.createDirectory(at: logDirectory, withIntermediateDirectories: true)
        }
    }
    
    private func cleanupOldLogs() {
        queue.async { [weak self] in
            guard let self = self else { return }
            
            let sevenDaysAgo = Date().addingTimeInterval(-7 * 24 * 60 * 60)
            
            guard let files = try? self.fileManager.contentsOfDirectory(at: self.logDirectory, includingPropertiesForKeys: [.creationDateKey]) else { return }
            
            for file in files {
                guard let attributes = try? self.fileManager.attributesOfItem(atPath: file.path),
                      let creationDate = attributes[.creationDate] as? Date else { continue }
                
                if creationDate < sevenDaysAgo {
                    try? self.fileManager.removeItem(at: file)
                    self.log("Deleted old log file: \(file.lastPathComponent)", level: .info)
                }
            }
        }
    }
    
    private func getCurrentLogFile() -> URL {
        if let current = currentLogFile {
            let currentHour = dateFormatter.string(from: Date())
            let fileModificationDate = (try? FileManager.default.attributesOfItem(atPath: current.path)[.modificationDate]) as? Date ?? Date()
            let fileHour = dateFormatter.string(from: fileModificationDate)
            if currentHour == fileHour {
                return current
            }
        }
        
        let fileName = "Authenticator_system_\(dateFormatter.string(from: Date())).log"
        let logFile = logDirectory.appendingPathComponent(fileName)
        currentLogFile = logFile
        
        log("=== Authenticator Started ===", level: .info)
        
        return logFile
    }
    
    private func getCurrentErrorLogFile() -> URL {
        if let current = currentErrorLogFile {
            let currentHour = dateFormatter.string(from: Date())
            let fileModificationDate = (try? FileManager.default.attributesOfItem(atPath: current.path)[.modificationDate]) as? Date ?? Date()
            let fileHour = dateFormatter.string(from: fileModificationDate)
            if currentHour == fileHour {
                return current
            }
        }
        
        let fileName = "Authenticator_error_\(dateFormatter.string(from: Date())).log"
        let logFile = logDirectory.appendingPathComponent(fileName)
        currentErrorLogFile = logFile
        
        return logFile
    }
    
    func log(_ message: String, level: LogLevel = .info) {
        queue.async { [weak self] in
            guard let self = self else { return }
            
            let timestamp = LogLevel.timestampFormatter.string(from: Date())
            let sanitizedMessage = self.sanitizeMessage(message)
            let logLine = "[\(timestamp)] [\(level.rawValue)] \(sanitizedMessage)\n"
            
            let logFile = self.getCurrentLogFile()
            
            if let fileHandle = try? FileHandle(forWritingTo: logFile) {
                fileHandle.seekToEndOfFile()
                if let data = logLine.data(using: .utf8) {
                    fileHandle.write(data)
                }
                fileHandle.closeFile()
            } else {
                try? logLine.write(to: logFile, atomically: true, encoding: .utf8)
            }
            
            if level == .error || level == .warning {
                self.logError(logLine)
            }
        }
    }
    
    private func logError(_ message: String) {
        let errorLogFile = getCurrentErrorLogFile()
        
        if let fileHandle = try? FileHandle(forWritingTo: errorLogFile) {
            fileHandle.seekToEndOfFile()
            if let data = message.data(using: .utf8) {
                fileHandle.write(data)
            }
            fileHandle.closeFile()
        } else {
            try? message.write(to: errorLogFile, atomically: true, encoding: .utf8)
        }
    }
    
    private func sanitizeMessage(_ message: String) -> String {
        var result = message
        
        result = result.replacingOccurrences(of: "otpauth://totp/", with: "otpauth://totp/******")
        
        result = result.replacingOccurrences(of: "otpauth-migration://", with: "otpauth-migration://******")
        
        let secretPattern = "(secret[=:]\\s*)([A-Za-z0-9]+)"
        if let regex = try? NSRegularExpression(pattern: secretPattern, options: .caseInsensitive) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "$1******")
        }
        
        let keyPattern = "(key[=:]\\s*)([A-Za-z0-9]+)"
        if let regex = try? NSRegularExpression(pattern: keyPattern, options: .caseInsensitive) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "$1******")
        }
        
        let passwordPattern = "(password[=:]\\s*)([A-Za-z0-9]+)"
        if let regex = try? NSRegularExpression(pattern: passwordPattern, options: .caseInsensitive) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "$1******")
        }
        
        let tokenPattern = "(token[=:]\\s*)([A-Za-z0-9]+)"
        if let regex = try? NSRegularExpression(pattern: tokenPattern, options: .caseInsensitive) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "$1******")
        }
        
        return result
    }
    
    enum LogLevel: String {
        case info = "INFO"
        case warning = "WARN"
        case error = "ERROR"
        case debug = "DEBUG"
        
        static let timestampFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            return formatter
        }()
    }
}