import SwiftUI
import AVFoundation

struct ImportView: View {
    @State private var selectedImageURL: URL?
    @State private var isShowingPicker = false
    @State private var isScanning = false
    @State private var scannedAccounts: [ParsedAccount] = []
    @State private var errorMessage: String?
    @State private var showError = false

    @State private var cameraSession: AVCaptureSession?
    @State private var cameraTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 20) {
            if let session = cameraSession {
                cameraScanningView(session: session)
            } else if isScanning {
                ProgressView("Scanning QR code...")
                    .padding()
            } else if scannedAccounts.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)

                    Text("Select an image containing a QR code")
                        .font(.headline)
                        .foregroundStyle(.secondary)

                    Text("PNG or JPG files are supported")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 40)

                VStack(spacing: 12) {
                    FilePickerButton(
                        title: "Select Image",
                        icon: "photo.on.rectangle"
                    ) {
                        isShowingPicker = true
                    }

                    Button {
                        startCameraScanning()
                    } label: {
                        Label("Scan with Camera", systemImage: "camera.viewfinder")
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(scannedAccounts.indices, id: \.self) { index in
                            AccountCard(account: scannedAccounts[index], onSave: {
                                saveAccount(at: index)
                            })
                        }
                    }
                    .padding(.horizontal)
                }
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: selectedImageURL) { _, newValue in
            if let url = newValue {
                scanImage(url: url)
            }
        }
        .fileImporter(
            isPresented: $isShowingPicker,
            allowedContentTypes: [.png, .jpeg],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    selectedImageURL = url
                }
            case .failure:
                break
            }
        }
        .alert("Error", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "Unknown error")
        }
    }

    @ViewBuilder
    private func cameraScanningView(session: AVCaptureSession) -> some View {
        VStack(spacing: 12) {
            CameraPreviewView(session: session)
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 12))

            Text("Point the camera at a QR code")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("Cancel", role: .cancel) {
                stopCameraScanning()
            }
            .buttonStyle(.bordered)
        }
        .padding()
    }

    private func startCameraScanning() {
        errorMessage = nil
        cameraTask = Task {
            let authorized = await requestCameraAccess()
            guard authorized else {
                await MainActor.run {
                    errorMessage = CameraError.notAuthorized.localizedDescription
                    showError = true
                }
                return
            }

            do {
                let stream = try await CameraService.shared.startScanning()
                if let session = await CameraService.shared.session {
                    await MainActor.run { cameraSession = session }
                }

                for await payload in stream {
                    if let account = QRScannerService.parseOTPAuthURL(payload) {
                        await MainActor.run {
                            scannedAccounts = [account]
                        }
                        break
                    }
                }
                await finishCameraScanning()
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    showError = true
                }
                await finishCameraScanning()
            }
        }
    }

    private func stopCameraScanning() {
        cameraTask?.cancel()
        Task { await finishCameraScanning() }
    }

    private func finishCameraScanning() async {
        await CameraService.shared.stopCamera()
        await MainActor.run { cameraSession = nil }
    }

    private func requestCameraAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        default:
            return false
        }
    }

    private func scanImage(url: URL) {
        isScanning = true
        errorMessage = nil
        scannedAccounts = []

        Task {
            do {
                let accounts = try await QRScannerService.shared.scanImage(from: url)
                await MainActor.run {
                    scannedAccounts = accounts
                    isScanning = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    showError = true
                    isScanning = false
                }
            }
        }
    }

    private func saveAccount(at index: Int) {
        guard index < scannedAccounts.count else { return }
        let parsed = scannedAccounts[index]

        do {
            try AccountStore.shared.addAccount(parsed, secret: parsed.secret)
            scannedAccounts.remove(at: index)
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}

struct AccountCard: View {
    let account: ParsedAccount
    let onSave: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "person.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.indigo)

                VStack(alignment: .leading, spacing: 2) {
                    Text(account.issuer.isEmpty ? "Unknown" : account.issuer)
                        .font(.headline)
                    Text(account.accountName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Save") {
                    onSave()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            HStack(spacing: 16) {
                Label("\(account.digits) digits", systemImage: "number")
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                Label("\(account.period)s", systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                Text(account.algorithm)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

#Preview {
    ImportView()
        .frame(width: 360, height: 400)
}
