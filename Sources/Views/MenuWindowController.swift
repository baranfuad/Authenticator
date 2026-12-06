import SwiftUI
import AppKit
import LocalAuthentication

@MainActor
class MenuWindowController: NSObject {
    private var window: NSWindow?
    private var currentItem: StatusMenuItem?

    func showWindow(with item: StatusMenuItem) {
        if let existingWindow = window, currentItem == item {
            existingWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        window?.close()

        currentItem = item
        let contentView = MenuContentView(selectedItem: item)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )

        window.title = "Authenticator"
        window.center()
        window.setFrameAutosaveName("MenuWindow")
        window.contentView = NSHostingView(rootView: contentView)
        window.isReleasedWhenClosed = false

        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.window = nil
                self?.currentItem = nil
            }
        }

        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func closeWindow() {
        window?.close()
    }
}

struct MenuContentView: View {
    let selectedItem: StatusMenuItem

    var body: some View {
        Group {
            switch selectedItem {
            case .about:
                AboutView()
            case .settings:
                SettingsView()
            case .quit:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AboutView: View {
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "key.fill")
                .font(.system(size: 64))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.indigo, .blue],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("Authenticator")
                .font(.largeTitle)
                .fontWeight(.semibold)

            Text("Version 1.0.0")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("Secure two-factor authentication app for MacOS")
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 40)

            AuthorSection()

            Spacer()

            Text("All data is securely stored in Apple Keychain")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(40)
    }
}

/// Author / project links shown in the About window.
/// Leave an optional field empty ("") to hide its row.
enum AppAuthor {
    static let name = "Baran Akter"
    static let githubUser = "baranfuad"
    static let email = "baranfuad@gmail.com"
    static let repoName = "Authenticator"
    static let xHandle = ""        // e.g. "baranfuad" (without @)
    static let website = ""        // e.g. "https://example.com"

    static var githubURL: URL? { URL(string: "https://github.com/\(githubUser)") }
    static var repoURL: URL? { URL(string: "https://github.com/\(githubUser)/\(repoName)") }
    static var emailURL: URL? { URL(string: "mailto:\(email)") }
    static var xURL: URL? { xHandle.isEmpty ? nil : URL(string: "https://x.com/\(xHandle)") }
    static var websiteURL: URL? { website.isEmpty ? nil : URL(string: website) }
}

struct AuthorSection: View {
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                AuthorIcon(name: "man", fallback: "person.crop.circle")
                Text("Developed by \(AppAuthor.name)")
                    .font(.callout)
                    .fontWeight(.medium)
            }

            HStack(spacing: 14) {
                AuthorLink(icon: "github", fallback: "chevron.left.forwardslash.chevron.right",
                           title: "GitHub", url: AppAuthor.githubURL)
                AuthorLink(icon: "email", fallback: "envelope", title: "Email", url: AppAuthor.emailURL)
                if let xURL = AppAuthor.xURL {
                    AuthorLink(icon: "x", fallback: "at", title: "X", url: xURL)
                }
                if let site = AppAuthor.websiteURL {
                    AuthorLink(icon: "layers", fallback: "globe", title: "Website", url: site)
                }
            }

            AuthorLink(icon: "star", fallback: "star", title: "Star on GitHub", url: AppAuthor.repoURL)
        }
    }
}

private struct AuthorIcon: View {
    let name: String
    let fallback: String

    var body: some View {
        if let image = NSImage(named: name) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
        } else {
            Image(systemName: fallback)
                .frame(width: 18, height: 18)
        }
    }
}

private struct AuthorLink: View {
    let icon: String
    let fallback: String
    let title: String
    let url: URL?

    var body: some View {
        if let url {
            Link(destination: url) {
                HStack(spacing: 6) {
                    AuthorIcon(name: icon, fallback: fallback)
                    Text(title)
                        .font(.callout)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .onHover { inside in
                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .help(url.absoluteString)
        }
    }
}

struct AlertBar: View {
    enum AlertType {
        case success
        case warning
        case error
        case info
        
        var color: Color {
            switch self {
            case .success: return .green
            case .warning: return .orange
            case .error: return .red
            case .info: return .blue
            }
        }
        
        var icon: String {
            switch self {
            case .success: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .error: return "xmark.circle.fill"
            case .info: return "info.circle.fill"
            }
        }
    }
    
    let message: String
    let type: AlertType
    @Binding var isVisible: Bool
    
    var body: some View {
        if isVisible {
            HStack(spacing: 8) {
                Image(systemName: type.icon)
                    .foregroundStyle(type.color)
                
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                
                Spacer()
                
                Button {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        isVisible = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(type.color.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(type.color.opacity(0.3), lineWidth: 1)
            )
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

struct SettingsView: View {
    @AppStorage("copyFeedback") private var copyFeedback = true
    @AppStorage("autoRefresh") private var autoRefresh = true
    @AppStorage("lockTimeout") private var lockTimeout = "300"
    @AppStorage("requireBiometric") private var requireBiometric = true
    @StateObject private var lockManager = LockManager.shared
    @State private var accountsCount = AccountStore.shared.accounts.count
    @State private var showClearWarning = false
    @State private var clearWarningMessage = ""
    @State private var importURL = ""
    @State private var showFileImporter = false
    /// Persistent import status shown right under the import button (progress, then the result).
    @State private var importStatus: String?
    @State private var isImporting = false

    var body: some View {
        Form {
            Section("Security") {
                Picker("Lock after", selection: $lockTimeout) {
                    ForEach(LockTimeout.allCases) { timeout in
                        Text(timeout.displayName).tag(timeout.rawValue)
                    }
                }
                .onChange(of: lockTimeout) { _, newValue in
                    lockManager.setTimeout(LockTimeout(rawValue: newValue) ?? .fiveMinutes)
                }
                Toggle("Require \(biometricType)", isOn: $requireBiometric)
            }

            Section("General") {
                Toggle("Copy notification", isOn: $copyFeedback)
                Toggle("Auto refresh codes", isOn: $autoRefresh)
            }

            Section {
                HStack {
                    Button("Export Backup") {
                        if let url = QRExportService.shared.saveBackup() {
                            flash("Backup saved: \(url.lastPathComponent)")
                        } else {
                            flash("Backup failed or cancelled")
                        }
                    }
                    Button("Restore Backup") {
                        let imported = QRExportService.shared.restoreBackup()
                        if imported > 0 {
                            accountsCount = AccountStore.shared.accounts.count
                            flash("Restored \(imported) account(s)")
                        } else {
                            flash("Restore failed or cancelled")
                        }
                    }
                }
            } header: {
                Text("Backup & Restore")
            } footer: {
                Text("Backups are encrypted with a password you choose. Use them to move accounts to another Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button(isImporting ? "Importing..." : "Import from Image(s)") {
                    showFileImporter = true
                }
                .disabled(isImporting)
                if let importStatus {
                    HStack(spacing: 8) {
                        if isImporting { ProgressView().controlSize(.small) }
                        Text(importStatus)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                HStack {
                    TextField("otpauth://totp/...", text: $importURL)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        if let pasteboardString = NSPasteboard.general.string(forType: .string) {
                            importURL = pasteboardString
                        }
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                    }
                    .help("Paste from clipboard")
                    Button("Import") {
                        importFromURL()
                    }
                    .disabled(importURL.isEmpty)
                }
            } header: {
                Text("Import Accounts")
            } footer: {
                Text("Import from one or more QR-code images (select several at once) or an otpauth:// URL.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.png, .jpeg],
                allowsMultipleSelection: true
            ) { result in
                handleImageImport(result)
            }

            Section("Data") {
                LabeledContent("Registered accounts", value: "\(accountsCount)")
                Button("Clear All Data", role: .destructive) {
                    let count = AccountStore.shared.accounts.count
                    clearAllData()
                    accountsCount = 0
                    flash("All \(count) accounts have been deleted")
                }
            }

            if showClearWarning {
                Section {
                    Label(clearWarningMessage, systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            accountsCount = AccountStore.shared.accounts.count
        }
    }
    
    private var biometricType: String {
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
            switch context.biometryType {
            case .touchID: return "Touch ID"
            case .faceID: return "Face ID"
            default: return "Biometric"
            }
        }
        return "Passcode"
    }

    private func clearAllData() {
        let accounts = AccountStore.shared.accounts
        for account in accounts {
            try? AccountStore.shared.deleteAccount(account)
        }
    }

    // Shows a transient status message in the AlertBar for 4 seconds.
    private func flash(_ message: String) {
        clearWarningMessage = message
        showClearWarning = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            showClearWarning = false
        }
    }

    private func importFromURL() {
        do {
            let summary = try QRExportService.shared.importFromURL(importURL)
            importURL = ""
            accountsCount = AccountStore.shared.accounts.count
            importStatus = "Done: \(summary.text). Total accounts: \(accountsCount)."
        } catch {
            importStatus = "Import failed: \(error.localizedDescription)"
        }
    }

    private func handleImageImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard !urls.isEmpty else { return }
            isImporting = true
            Task { @MainActor in
                var summary = ImportSummary()
                var found = 0
                var unreadableFiles = 0
                for (fileIndex, url) in urls.enumerated() {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    importStatus = "Reading image \(fileIndex + 1)/\(urls.count)..."
                    let accounts: [ParsedAccount]
                    do {
                        accounts = try await QRExportService.shared.accountsInImage(url: url)
                    } catch {
                        unreadableFiles += 1
                        Logger.shared.log("Image import: file \(fileIndex + 1) unreadable: \(error.localizedDescription)", level: .error)
                        continue
                    }
                    found += accounts.count
                    for account in accounts {
                        QRExportService.shared.importAccount(account, into: &summary)
                        importStatus = "Image \(fileIndex + 1)/\(urls.count): \(summary.processed)/\(found) accounts - \(summary.text)"
                        await Task.yield()
                    }
                }
                accountsCount = AccountStore.shared.accounts.count
                var final = "Done: \(urls.count) image(s), \(found) account(s) found - \(summary.text)."
                if unreadableFiles > 0 { final += " \(unreadableFiles) image(s) had no readable QR code." }
                final += " Total accounts: \(accountsCount)."
                importStatus = final
                isImporting = false
                Logger.shared.log("Image import: \(urls.count) files, \(found) found, \(summary.text), \(unreadableFiles) unreadable", level: .info)
            }
        case .failure(let error):
            flash(error.localizedDescription)
        }
    }
}