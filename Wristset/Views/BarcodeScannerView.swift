import AVFoundation
import SwiftUI

struct BarcodeScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cameraError: String?
    let onScan: (String) -> Void

    var body: some View {
        ZStack {
            BarcodeCameraPreview(onScan: onScan, onError: { cameraError = $0 })
                .ignoresSafeArea()
            if let cameraError {
                ContentUnavailableView("Scanner unavailable", systemImage: "camera.fill",
                                       description: Text(cameraError))
                    .padding()
            } else {
                VStack {
                    Spacer()
                    Text("Hold a food barcode in front of the camera")
                        .font(.subheadline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 28)
                }
            }
        }
        .background(.black)
        .navigationTitle("Scan Barcode")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
        }
    }
}

private struct BarcodeCameraPreview: UIViewControllerRepresentable {
    let onScan: (String) -> Void
    let onError: (String) -> Void

    func makeUIViewController(context: Context) -> BarcodeCaptureViewController {
        let controller = BarcodeCaptureViewController()
        controller.onScan = onScan
        controller.onError = onError
        return controller
    }

    func updateUIViewController(_ controller: BarcodeCaptureViewController, context: Context) {
        controller.onScan = onScan
        controller.onError = onError
    }
}

private final class BarcodeCaptureViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let captureSession = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "net.truelabsllc.wristset.barcode-camera")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var isConfigured = false
    private var hasScanned = false
    var onScan: ((String) -> Void)?
    var onError: ((String) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        requestCameraAccess()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async { [captureSession] in
            if captureSession.isRunning { captureSession.stopRunning() }
        }
    }

    private func requestCameraAccess() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureCamera()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.configureCamera()
                    } else {
                        self.onError?("Allow camera access in Settings to scan, or cancel and search by name.")
                    }
                }
            }
        case .denied, .restricted:
            onError?("Allow camera access in Settings to scan, or cancel and search by name.")
        @unknown default:
            onError?("Camera access isn't available. Cancel and search by name instead.")
        }
    }

    private func configureCamera() {
        guard !isConfigured else { return }
        guard let device = AVCaptureDevice.default(for: .video) else {
            onError?("No camera is available on this device. Cancel and search by name instead.")
            return
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            let output = AVCaptureMetadataOutput()
            captureSession.beginConfiguration()
            defer { captureSession.commitConfiguration() }
            if captureSession.canSetSessionPreset(.high) { captureSession.sessionPreset = .high }
            guard captureSession.canAddInput(input) else {
                onError?("The camera couldn't be started. Cancel and search by name instead.")
                return
            }
            captureSession.addInput(input)
            guard captureSession.canAddOutput(output) else {
                onError?("The barcode scanner couldn't be started. Cancel and search by name instead.")
                return
            }
            captureSession.addOutput(output)
            let barcodeTypes: [AVMetadataObject.ObjectType] = [.ean8, .ean13, .upce]
            output.metadataObjectTypes = barcodeTypes.filter(output.availableMetadataObjectTypes.contains)
            guard !output.metadataObjectTypes.isEmpty else {
                onError?("This camera can't scan supported food barcodes. Cancel and search by name instead.")
                return
            }
            output.setMetadataObjectsDelegate(self, queue: .main)
            let layer = AVCaptureVideoPreviewLayer(session: captureSession)
            layer.videoGravity = .resizeAspectFill
            view.layer.addSublayer(layer)
            previewLayer = layer
            isConfigured = true
            sessionQueue.async { [captureSession] in captureSession.startRunning() }
        } catch {
            onError?("The camera couldn't be started: \(error.localizedDescription)")
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard !hasScanned,
              let barcode = metadataObjects
                .compactMap({ $0 as? AVMetadataMachineReadableCodeObject })
                .first(where: { [.ean8, .ean13, .upce].contains($0.type) })?
                .stringValue else { return }
        hasScanned = true
        onScan?(barcode)
    }
}
