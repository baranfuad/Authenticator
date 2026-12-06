import SwiftUI
import LocalAuthentication

struct AccountsPopoverView: View {
    @StateObject private var lockManager = LockManager.shared
    @StateObject private var timeSkew = TimeSkewService.shared
    @State private var isAuthenticating = false
    @State private var authFailed = false
    
    var body: some View {
        ZStack {
            if lockManager.isLocked {
                LockScreenView(
                    isAuthenticating: $isAuthenticating,
                    authFailed: $authFailed,
                    onUnlock: {
                        Task {
                            _ = await lockManager.authenticateAndUnlock()
                        }
                    }
                )
            } else {
                mainContent
            }
        }
        .frame(width: 360, height: 480)
        .onAppear {
            if lockManager.isLocked {
                Task {
                    _ = await lockManager.authenticateAndUnlock()
                }
            }
        }
    }
    
    private var mainContent: some View {
        ZStack {
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                CustomHeader()

                if timeSkew.isSignificant {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.badge.exclamationmark")
                            .foregroundStyle(.orange)
                        Text("Your clock is off by ~\(Int(abs(timeSkew.driftSeconds)))s. Codes may fail\u{2014}sync your Mac's date & time.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.orange.opacity(0.12))
                }

                AccountsListView()
            }
        }
        .task {
            await timeSkew.check()
        }
    }
}

struct LockScreenView: View {
    @Binding var isAuthenticating: Bool
    @Binding var authFailed: Bool
    let onUnlock: () -> Void
    
    @State private var showUnlockButton = false
    
    var body: some View {
        ZStack {
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                .ignoresSafeArea()
            
            VStack(spacing: 24) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.secondary)
                
                Text("Authenticator Locked")
                    .font(.title2)
                    .fontWeight(.semibold)
                
                Text("Your codes are protected")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                
                if authFailed {
                    Text("Authentication failed")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                
                if showUnlockButton {
                    Button {
                        onUnlock()
                    } label: {
                        Label("Unlock", systemImage: "faceid")
                            .frame(width: 140)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    showUnlockButton = true
                }
            }
        }
    }
}

struct AccountsListView: View {
    @StateObject private var store = AccountStore.shared
    @State private var searchText = ""
    @State private var debouncedSearch = ""

    private var filteredAccounts: [AccountWithSecret] {
        let all = store.getAllAccountsWithSecrets()
        let query = debouncedSearch.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return all }
        return all.filter {
            $0.account.issuer.localizedCaseInsensitiveContains(query) ||
            $0.account.accountName.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let loadError = store.loadError {
                // Shown instead of an empty list: the vault exists but could not be read.
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.lock.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.orange)
                    Text("Accounts could not be read")
                        .font(.headline)
                    Text("No data was changed or deleted. Allow Keychain access when macOS asks, then try again.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Text(loadError)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                    Button("Try Again") { store.reload() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.accounts.isEmpty {
                VStack(spacing: 20) {
                    Image(systemName: "key.viewfinder")
                        .font(.system(size: 48))
                        .foregroundStyle(.tertiary)

                    VStack(spacing: 6) {
                        Text("No accounts yet")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text("Scan a QR code or import from Settings to add one.")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Search", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 8)
                .padding(.top, 6)
                .task(id: searchText) {
                    // Debounce ~0.1s so filtering does not run on every keystroke.
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    debouncedSearch = searchText
                }

                if filteredAccounts.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.title)
                            .foregroundStyle(.tertiary)
                        Text("No accounts match \"\(debouncedSearch)\"")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(filteredAccounts) { accountWithSecret in
                            CodeGeneratorView(accountWithSecret: accountWithSecret)
                                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                                .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
        }
    }
}

struct ManualEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var issuer = ""
    @State private var accountName = ""
    @State private var secret = ""
    @State private var showError = false
    @State private var errorMessage = ""

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Spacer()

                Text("Manual Entry")
                    .font(.headline)

                Spacer()

                Button("Save") {
                    saveAccount()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isValid)
            }
            .padding()

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Service (Issuer)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("e.g. Google, GitHub", text: $issuer)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Account Name")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("e.g. user@example.com", text: $accountName)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Secret Key")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("Base32 secret", text: $secret)
                        .textFieldStyle(.roundedBorder)
                }
            }
            .padding(.horizontal)

            Spacer()
        }
        .frame(width: 360, height: 400)
        .alert("Error", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
    }

    private var isValid: Bool {
        !issuer.isEmpty && !accountName.isEmpty && !secret.isEmpty
    }

    private func saveAccount() {
        do {
            try AccountStore.shared.addAccountManually(
                issuer: issuer,
                accountName: accountName,
                secret: secret
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}

#Preview {
    AccountsPopoverView()
}