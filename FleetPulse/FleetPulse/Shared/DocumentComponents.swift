import SwiftUI
import PhotosUI
import QuickLook
import UniformTypeIdentifiers
import UIKit

// MARK: - Picking

enum AttachmentSlot: Hashable {
    case document(DocumentKind)
    case profilePhoto

    /// Documents keep enough resolution to stay legible; profile photos are small.
    var maxImageDimension: CGFloat {
        switch self {
        case .document: 2000
        case .profilePhoto: 800
        }
    }

    var allowsPDF: Bool {
        if case .document = self { return true }
        return false
    }
}

struct AttachmentRequest: Equatable {
    enum Source: Equatable {
        case photos
        case files
    }

    var slot: AttachmentSlot
    var source: Source
}

extension View {
    /// Hosts one photo picker and one file importer for a whole form. Rows set `request`;
    /// the picked, compressed file comes back through `onPicked`.
    func attachmentPickers(
        request: Binding<AttachmentRequest?>,
        onPicked: @escaping (AttachmentSlot, PickedFile) -> Void
    ) -> some View {
        modifier(AttachmentPickerModifier(request: request, onPicked: onPicked))
    }

    /// Presents a Quick Look preview (with share/save) whenever `file` is set.
    func documentPreview(_ file: Binding<PickedFile?>) -> some View {
        modifier(DocumentPreviewModifier(file: file))
    }
}

private struct AttachmentPickerModifier: ViewModifier {
    @Binding var request: AttachmentRequest?
    let onPicked: (AttachmentSlot, PickedFile) -> Void

    @State private var pendingSlot: AttachmentSlot?
    @State private var photoItem: PhotosPickerItem?
    @State private var errorMessage: String?

    private static let maxPDFBytes = 10 * 1024 * 1024

    private func presented(_ source: AttachmentRequest.Source) -> Binding<Bool> {
        Binding(
            get: { request?.source == source },
            set: { isPresented in
                if !isPresented, request?.source == source { request = nil }
            }
        )
    }

    private var allowedFileTypes: [UTType] {
        let slot = request?.slot ?? pendingSlot
        return slot?.allowsPDF == true ? [.pdf, .image] : [.image]
    }

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: presented(.photos), selection: $photoItem, matching: .images)
            .fileImporter(isPresented: presented(.files), allowedContentTypes: allowedFileTypes) { result in
                handleFile(result)
            }
            .onChange(of: request) { _, newValue in
                if let newValue { pendingSlot = newValue.slot }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task { await loadPhoto(item) }
            }
            .alert(
                "Couldn't Attach File",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
        guard let slot = pendingSlot else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let jpeg = ImageCompressor.compressedJPEG(from: data, maxDimension: slot.maxImageDimension, quality: 0.7)
            else {
                errorMessage = "That photo couldn't be read. Try a different one."
                return
            }
            onPicked(slot, PickedFile(data: jpeg, type: .image))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleFile(_ result: Result<URL, Error>) {
        guard let slot = pendingSlot else { return }
        switch result {
        case .failure(let error):
            errorMessage = error.localizedDescription
        case .success(let url):
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let type = UTType(filenameExtension: url.pathExtension)
                if type?.conforms(to: .pdf) == true {
                    guard slot.allowsPDF else {
                        errorMessage = "Choose an image for the profile photo."
                        return
                    }
                    guard data.count <= Self.maxPDFBytes else {
                        errorMessage = "PDFs must be 10 MB or smaller."
                        return
                    }
                    onPicked(slot, PickedFile(data: data, type: .pdf))
                } else if let jpeg = ImageCompressor.compressedJPEG(from: data, maxDimension: slot.maxImageDimension, quality: 0.7) {
                    onPicked(slot, PickedFile(data: jpeg, type: .image))
                } else {
                    errorMessage = "This file isn't a supported image or PDF."
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Preview

private struct DocumentPreviewModifier: ViewModifier {
    @Binding var file: PickedFile?
    @State private var url: URL?

    func body(content: Content) -> some View {
        content
            .quickLookPreview($url)
            .onChange(of: file) { _, newValue in
                guard let newValue else { return }
                url = DocumentPreviewFiles.write(newValue)
                file = nil
            }
            .onChange(of: url) { oldValue, newValue in
                // Delete the decrypted temp copy as soon as the preview closes.
                if newValue == nil, let oldValue {
                    try? FileManager.default.removeItem(at: oldValue)
                }
            }
    }
}

enum DocumentPreviewFiles {
    private static var directory: URL {
        FileManager.default.temporaryDirectory.appending(path: "DocumentPreview", directoryHint: .isDirectory)
    }

    static func write(_ file: PickedFile) -> URL? {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appending(path: "\(UUID().uuidString).\(file.type.fileExtension)")
            try file.data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        } catch {
            return nil
        }
    }

    /// Removes any preview copies left behind (e.g. if the app was killed mid-preview).
    static func purge() {
        try? FileManager.default.removeItem(at: directory)
    }
}

// MARK: - Rows

struct DocumentThumbnail: View {
    let file: PickedFile?
    let kind: DocumentKind
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let file, file.type == .image, let image = UIImage(data: file.data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: file?.type == .pdf ? "doc.richtext.fill" : kind.symbol)
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(file == nil ? Color.secondary : Theme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.tertiarySystemFill))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A form row for attaching, viewing, replacing or removing one document.
struct DocumentAttachRow: View {
    let kind: DocumentKind
    let file: PickedFile?
    var isRequired = false
    /// Overrides the kind's title, e.g. "Fuel receipt".
    var title: String? = nil
    let onPick: (AttachmentRequest.Source) -> Void
    let onView: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            DocumentThumbnail(file: file, kind: kind)

            VStack(alignment: .leading, spacing: 2) {
                Text(title ?? kind.title)
                    .font(.subheadline.weight(.medium))
                if let file {
                    Label(file.type == .pdf ? "PDF attached" : "Photo attached", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.good)
                } else {
                    Text(isRequired ? "Required" : "Optional")
                        .font(.caption)
                        .foregroundStyle(isRequired ? Theme.caution : Color.secondary)
                }
            }

            Spacer()

            Menu {
                if file != nil {
                    Button("View", systemImage: "eye", action: onView)
                }
                Button("Choose Photo", systemImage: "photo.on.rectangle") { onPick(.photos) }
                Button("Choose File (PDF or Image)", systemImage: "folder") { onPick(.files) }
                if file != nil {
                    Button("Remove", systemImage: "trash", role: .destructive, action: onRemove)
                }
            } label: {
                Text(file == nil ? "Add" : "Change")
                    .font(.subheadline.weight(.semibold))
            }
            .accessibilityLabel(file == nil ? "Add \(title ?? kind.title)" : "Change \(title ?? kind.title)")
        }
        .padding(.vertical, 2)
    }
}

/// A read-only vault row for a saved document.
struct VaultDocumentRow: View {
    let document: FleetDocument

    var body: some View {
        HStack(spacing: 12) {
            DocumentThumbnail(file: document.file, kind: document.kind, size: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(document.kind.title)
                    .font(.subheadline.weight(.medium))
                if let number = document.documentNumber, !number.isEmpty {
                    Text(number)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let expiry = document.expiryDate {
                    HStack(spacing: 6) {
                        Text("Valid till \(expiry.shortDate)")
                            .font(.caption)
                            .foregroundStyle(expiry.expiryState.color)
                        ExpiryBadge(title: document.kind.shortTitle, date: expiry)
                    }
                } else {
                    Text("Added \(document.addedAt.shortDate)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Image(systemName: "eye")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the document")
    }
}

// MARK: - Avatar

struct CrewAvatar: View {
    let initials: String
    let photoData: Data?
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let photoData, let image = UIImage(data: photoData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(initials)
                    .font(.system(size: size * 0.36, weight: .bold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.goodFill)
                    .foregroundStyle(.tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

// MARK: - Sharing

struct ExportedFile: Identifiable {
    let id = UUID()
    let url: URL
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
