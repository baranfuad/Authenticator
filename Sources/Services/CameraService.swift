import AVFoundation
import Vision

actor CameraService {
    static let shared = CameraService()

    // AVCaptureSession is internally thread-safe, so it is held nonisolated to let
    // the view read it for preview without crossing the actor boundary.
    nonisolated(unsafe) private var captureSession: AVCaptureSession?
    nonisolated(unsafe) private var frameDelegate: FrameDelegate?
    private var continuation: AsyncStream<String>.Continuation?

    private init() {}

    // Read-only access to the running session for the preview layer (session is
    // internally thread-safe, so exposing it nonisolated is sound).
    nonisolated var session: AVCaptureSession? { captureSession }

    // Starts capture and returns a stream of otpauth QR payloads. Consume with `for await`.
    func startScanning() throws -> AsyncStream<String> {
        let session = AVCaptureSession()
        session.sessionPreset = .high

        guard let camera = AVCaptureDevice.default(for: .video) else {
            throw CameraError.noCameraAvailable
        }

        let input = try AVCaptureDeviceInput(device: camera)
        if session.canAddInput(input) {
            session.addInput(input)
        } else {
            throw CameraError.cannotAddInput
        }

        let (stream, continuation) = AsyncStream<String>.makeStream()
        self.continuation = continuation

        let output = AVCaptureVideoDataOutput()
        let delegate = FrameDelegate(continuation: continuation)
        output.setSampleBufferDelegate(delegate, queue: DispatchQueue(label: "camera.queue"))
        self.frameDelegate = delegate

        if session.canAddOutput(output) {
            session.addOutput(output)
        } else {
            throw CameraError.cannotAddOutput
        }

        self.captureSession = session
        session.startRunning()
        return stream
    }

    func stopCamera() {
        captureSession?.stopRunning()
        captureSession = nil
        frameDelegate = nil
        continuation?.finish()
        continuation = nil
    }
}

enum CameraError: Error, LocalizedError {
    case noCameraAvailable
    case cannotAddInput
    case cannotAddOutput
    case notAuthorized
    
    var errorDescription: String? {
        switch self {
        case .noCameraAvailable: return "No camera available"
        case .cannotAddInput: return "Cannot add camera input"
        case .cannotAddOutput: return "Cannot add video output"
        case .notAuthorized: return "Camera access not authorized"
        }
    }
}

private final class FrameDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let continuation: AsyncStream<String>.Continuation?
    
    init(continuation: AsyncStream<String>.Continuation?) {
        self.continuation = continuation
    }
    
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // Already on the dedicated camera.queue; process synchronously (no Task needed).
        processFrame(pixelBuffer)
    }
    
    private func processFrame(_ pixelBuffer: CVPixelBuffer) {
        let continuation = self.continuation
        let request = VNDetectBarcodesRequest { request, error in
            guard error == nil,
                  let results = request.results as? [VNBarcodeObservation] else { return }
            
            for barcode in results {
                if let payload = barcode.payloadStringValue, payload.hasPrefix("otpauth") {
                    continuation?.yield(payload)
                }
            }
        }
        request.symbologies = [.qr]
        
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        try? handler.perform([request])
    }
}