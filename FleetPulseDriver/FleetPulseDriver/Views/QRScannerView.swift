import SwiftUI
import UIKit
import AVFoundation

/// Full-screen camera that reads the owner's sign-in QR.
struct QRScannerSheet: View {
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                switch access {
                case .authorized:
                    QRScannerView { code in
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        dismiss()
                        onCode(code)
                    }
                    .ignoresSafeArea()
                    viewfinder
                case .notDetermined:
                    ProgressView().tint(.white)
                default:
                    ContentUnavailableView {
                        Label("Camera Access Is Off", systemImage: "camera.fill")
                    } description: {
                        Text("Allow the camera in Settings to scan the sign-in QR, or go back and paste the link instead.")
                    } actions: {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .foregroundStyle(.white)
                }
            }
            .navigationTitle("Scan Sign-in QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task {
                if access == .notDetermined {
                    _ = await AVCaptureDevice.requestAccess(for: .video)
                    access = AVCaptureDevice.authorizationStatus(for: .video)
                }
            }
        }
    }

    private var viewfinder: some View {
        VStack {
            Spacer()
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.white.opacity(0.9), lineWidth: 4)
                .frame(width: 250, height: 250)
            Text("Point at the QR on your owner's phone")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.top, 20)
            Spacer()
        }
        .allowsHitTesting(false)
    }
}

/// Camera preview that reports the first QR it sees.
struct QRScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerController {
        let controller = QRScannerController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ controller: QRScannerController, context: Context) {}
}

final class QRScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let camera = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input) else { return }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer)
        preview = layer
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Starting the camera blocks, so keep it off the main thread.
        let box = CaptureSessionBox(session: session)
        DispatchQueue.global(qos: .userInitiated).async { box.session.startRunning() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let box = CaptureSessionBox(session: session)
        DispatchQueue.global(qos: .userInitiated).async { box.session.stopRunning() }
    }

    // Delivered on the main queue (set above).
    nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject],
                                    from connection: AVCaptureConnection) {
        guard let text = (metadataObjects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
        MainActor.assumeIsolated {
            guard !finished else { return }
            finished = true
            onCode?(text)
        }
    }
}

/// Lets the capture session be started and stopped on a background queue, as Apple recommends.
/// AVCaptureSession is thread-safe for these calls but isn't marked Sendable.
nonisolated private final class CaptureSessionBox: @unchecked Sendable {
    let session: AVCaptureSession
    init(session: AVCaptureSession) { self.session = session }
}
