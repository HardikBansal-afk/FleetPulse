import SwiftUI
import PhotosUI
import UIKit
import VisionKit
import UniformTypeIdentifiers

/// The result of a scan: the recognised text and the file itself (kept as the receipt or invoice).
struct ScanCapture {
    let text: String
    let file: PickedFile
}

/// A "Scan" button for forms. Offers the document camera, a photo or a file, runs on-device OCR,
/// and hands back the text and the file. Each form decides which fields to fill from it.
struct ScanButton: View {
    var title = "Scan to Fill"
    var subtitle: String? = nil
    let onScanned: (ScanCapture) async -> Void

    @State private var showCamera = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        Menu {
            if VNDocumentCameraViewController.isSupported {
                Button("Scan with Camera", systemImage: "doc.viewfinder") { showCamera = true }
            }
            Button("Choose Photo", systemImage: "photo.on.rectangle") { showPhotos = true }
            Button("Choose File (PDF or Image)", systemImage: "folder") { showFiles = true }
        } label: {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: isWorking ? "hourglass" : "text.viewfinder")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 32, height: 32)
                    .background(Theme.goodFill, in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(isWorking ? "Reading…" : title)
                        .font(Theme.Font.rowTitle)
                        .foregroundStyle(.primary)
                    Text(subtitle ?? (FleetIntelligence.isAvailable
                                      ? "On-device OCR + Apple Intelligence fill the fields for you to check."
                                      : "On-device OCR fills the fields for you to check."))
                        .font(Theme.Font.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if isWorking { ProgressView() }
            }
        }
        .disabled(isWorking)
        .fullScreenCover(isPresented: $showCamera) {
            DocumentCameraView { images in
                showCamera = false
                guard !images.isEmpty else { return }
                Task { await process(images: images) }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf, .image]) { result in
            Task { await process(fileResult: result) }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                defer { photoItem = nil }
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await process(images: [image])
                } else {
                    errorMessage = "That photo couldn't be read."
                }
            }
        }
        .alert(
            "Couldn't Read the Scan",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func process(images: [UIImage]) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let text = try await TextRecognizer.text(from: images)
            // Keep the first page as the attached receipt/invoice, compressed like other attachments.
            let jpeg = await Task.detached(priority: .userInitiated) {
                images.first.flatMap { $0.jpegData(compressionQuality: 1) }
                    .flatMap { ImageCompressor.compressedJPEG(from: $0, maxDimension: 2000, quality: 0.7) }
            }.value
            let file = PickedFile(data: jpeg ?? Data(), type: .image)
            await onScanned(ScanCapture(text: text, file: file))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func process(fileResult: Result<URL, Error>) async {
        switch fileResult {
        case .failure(let error):
            errorMessage = error.localizedDescription
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                errorMessage = "That file couldn't be opened."
                return
            }
            let isPDF = UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true
            if isPDF {
                isWorking = true
                defer { isWorking = false }
                let file = PickedFile(data: data, type: .pdf)
                do {
                    let text = try await TextRecognizer.text(from: file)
                    await onScanned(ScanCapture(text: text, file: file))
                } catch {
                    errorMessage = error.localizedDescription
                }
            } else if let image = UIImage(data: data) {
                await process(images: [image])
            } else {
                errorMessage = "This file isn't a supported image or PDF."
            }
        }
    }
}

/// A small note under a scanned form telling the user how the fields were filled.
struct ScanResultNote: View {
    let method: ScanMethod
    var filledCount: Int

    var body: some View {
        Label(
            filledCount > 0
                ? "\(method.rawValue): \(filledCount) field\(filledCount == 1 ? "" : "s") filled. Check them before saving."
                : "Nothing could be read with confidence. Please fill the fields in.",
            systemImage: method == .appleIntelligence ? SymbolResolver.resolve("apple.intelligence", fallback: "sparkles") : "text.viewfinder"
        )
        .font(Theme.Font.caption)
        .foregroundStyle(filledCount > 0 ? Theme.good : Theme.caution)
    }
}

// MARK: - Document camera

struct DocumentCameraView: UIViewControllerRepresentable {
    let onFinish: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([UIImage]) -> Void
        init(onFinish: @escaping ([UIImage]) -> Void) { self.onFinish = onFinish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onFinish([])
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onFinish([])
        }
    }
}
