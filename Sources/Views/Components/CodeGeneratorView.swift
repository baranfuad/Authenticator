import SwiftUI
import AppKit
import Combine

struct CodeGeneratorView: View {
    let accountWithSecret: AccountWithSecret
    @State private var currentCode: String = ""
    @State private var timeRemaining: Int = 30
    @State private var showCopied = false
    @State private var isEditing = false
    @State private var editIssuer: String = ""
    @State private var editAccountName: String = ""

    // Timer is created on appear and torn down on disappear, so no countdown runs
    // while the popover is closed (battery: nothing ticks in the background).
    @State private var timer: AnyCancellable?

    var body: some View {
        ZStack {
            if isEditing {
                editingView
            } else {
                codeView
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            deleteAccount()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button {
                            startEditing()
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .tint(.blue)
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            updateCode()
            timer = Timer.publish(every: 1, on: .main, in: .common)
                .autoconnect()
                .sink { _ in updateTime() }
        }
        .onDisappear {
            timer?.cancel()
            timer = nil
        }
    }

    private var codeView: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(accountWithSecret.account.issuer.isEmpty ? "Unknown" : accountWithSecret.account.issuer)
                    .font(.footnote)
                    .fontWeight(.medium)
                Text(accountWithSecret.account.accountName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Text(formattedCode)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .opacity(showCopied ? 0 : 1)
                .overlay {
                    if showCopied {
                        Text("Copied!")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.green)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }

            countdownRing
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .frame(height: 40)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture {
            copyToClipboard()
        }
    }

    // Circular countdown showing seconds left; turns red in the last 5 seconds.
    private var countdownRing: some View {
        ZStack {
            Circle()
                .stroke(progressColor.opacity(0.2), lineWidth: 2)
            Circle()
                .trim(from: 0, to: progressWidth)
                .stroke(progressColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: progressWidth)
            Text("\(timeRemaining)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(progressColor)
        }
        .frame(width: 24, height: 24)
    }
    
    private var progressWidth: Double {
        Double(timeRemaining) / 30.0
    }
    
    private var progressColor: Color {
        timeRemaining <= 5 ? .red : .blue
    }

    private var editingView: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Issuer")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Issuer", text: $editIssuer)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Account")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Account", text: $editAccountName)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                }
            }

            HStack(spacing: 8) {
                Button {
                    cancelEditing()
                } label: {
                    Label("Cancel", systemImage: "xmark")
                        .font(.caption)
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    saveEditing()
                } label: {
                    Label("Save", systemImage: "checkmark")
                        .font(.caption)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var formattedCode: String {
        guard currentCode.count == 6 else { return currentCode }
        let mid = currentCode.index(currentCode.startIndex, offsetBy: 3)
        return "\(currentCode[..<mid]) \(currentCode[mid...])"
    }

    private func updateCode() {
        let secret = accountWithSecret.secret
        let account = accountWithSecret.account
        currentCode = TOTPService.shared.generateCode(
            secret: secret,
            digits: account.digits,
            period: account.period,
            algorithm: account.algorithm
        ) ?? "------"
        timeRemaining = TOTPService.shared.timeRemaining(period: account.period)
    }

    private func updateTime() {
        let account = accountWithSecret.account
        timeRemaining = TOTPService.shared.timeRemaining(period: account.period)
        if timeRemaining == account.period - 1 {
            updateCode()
        }
    }

    private func copyToClipboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(currentCode, forType: .string)

        withAnimation(.easeInOut(duration: 0.2)) {
            showCopied = true
        }

        HapticService.shared.playSuccess()

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation(.easeInOut(duration: 0.3)) {
                showCopied = false
            }
        }
    }

    private func deleteAccount() {
        do {
            try AccountStore.shared.deleteAccount(accountWithSecret.account)
            Logger.shared.log("Account deleted: \(accountWithSecret.account.issuer)", level: .info)
        } catch {
            Logger.shared.log("Delete error: \(error.localizedDescription)", level: .error)
        }
    }

    private func startEditing() {
        editIssuer = accountWithSecret.account.issuer
        editAccountName = accountWithSecret.account.accountName
        isEditing = true
    }

    private func cancelEditing() {
        isEditing = false
    }

    private func saveEditing() {
        var account = accountWithSecret.account
        account.issuer = editIssuer
        account.accountName = editAccountName

        do {
            try AccountStore.shared.updateAccount(account)
            Logger.shared.log("Account updated: \(editIssuer)/\(editAccountName)", level: .info)
            isEditing = false
        } catch {
            Logger.shared.log("Update error: \(error.localizedDescription)", level: .error)
        }
    }
}

#Preview {
    let account = Account(issuer: "Google", accountName: "user@gmail.com")
    let accountWithSecret = AccountWithSecret(account: account, secret: "JBSWY3DPEHPK3PXP")
    return CodeGeneratorView(accountWithSecret: accountWithSecret)
        .padding()
}