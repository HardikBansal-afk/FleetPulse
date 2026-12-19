import Foundation
import UIKit
import Vision
import PDFKit

/// On-device OCR with Apple's Vision framework. Nothing leaves the phone.
nonisolated enum TextRecognizer {
    enum RecognitionError: LocalizedError {
        case unreadableImage
        case noText

        var errorDescription: String? {
            switch self {
            case .unreadableImage: "That file couldn't be read as an image or PDF."
            case .noText: "No text was found. Try a sharper, well-lit photo."
            }
        }
    }

    /// Text from a picked file (image or PDF), one recognised line per line.
    static func text(from file: PickedFile) async throws -> String {
        switch file.type {
        case .image:
            guard let image = UIImage(data: file.data) else { throw RecognitionError.unreadableImage }
            return try await text(from: [image])
        case .pdf:
            guard let document = PDFDocument(data: file.data) else { throw RecognitionError.unreadableImage }
            // Digital PDFs already carry text; scanned ones need OCR.
            if let embedded = document.string?.trimmingCharacters(in: .whitespacesAndNewlines), embedded.count > 40 {
                return embedded
            }
            var pages: [UIImage] = []
            for index in 0..<min(document.pageCount, 3) {
                guard let page = document.page(at: index) else { continue }
                let bounds = page.bounds(for: .mediaBox)
                let scale = 2000 / max(bounds.width, bounds.height, 1)
                pages.append(page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox))
            }
            return try await text(from: pages)
        }
    }

    /// Text from one or more images (e.g. the pages of a document-camera scan).
    static func text(from images: [UIImage]) async throws -> String {
        var pages: [String] = []
        for image in images {
            guard let cgImage = image.cgImage else { continue }
            let page = try await recognize(cgImage, orientation: CGImagePropertyOrientation(image.imageOrientation))
            if !page.isEmpty { pages.append(page) }
        }
        let text = pages.joined(separator: "\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw RecognitionError.noText }
        return text
    }

    private static func recognize(_ image: CGImage, orientation: CGImagePropertyOrientation) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.automaticallyDetectsLanguage = true

                let handler = VNImageRequestHandler(cgImage: image, orientation: orientation)
                do {
                    try handler.perform([request])
                    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    continuation.resume(returning: lines.joined(separator: "\n"))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

nonisolated extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
