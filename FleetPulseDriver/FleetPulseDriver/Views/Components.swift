import SwiftUI
import UIKit
import PhotosUI

// MARK: - Theme (same pastel palette as the owner app; red only for "don't drive")

enum DriverTheme {
    static let good = dynamic(light: 0x3E9B6E, dark: 0x8FD9B0)
    static let caution = dynamic(light: 0xC9731F, dark: 0xF7BE86)
    static let alert = dynamic(light: 0xD0504B, dark: 0xF4A3A0)
    static let goodFill = dynamic(light: 0xDDF3E6, dark: 0x1F3A2C)
    static let cautionFill = dynamic(light: 0xFDE8D2, dark: 0x3F2C1B)
    static let alertFill = dynamic(light: 0xFADCDA, dark: 0x45231F)
    static let accent = Color(UIColor(hex: 0x3E9B6E))
    static let surface = Color(.secondarySystemGroupedBackground)
    static let background = Color(.systemGroupedBackground)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Double {
    var inr: String { formatted(.currency(code: "INR").precision(.fractionLength(0...2))) }
    var km: String { "\(formatted(.number.precision(.fractionLength(0)))) km" }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension View {
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DriverTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Small views

struct StatusPill: View {
    let text: String
    let color: Color
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(color)
        .background(color.opacity(0.15), in: Capsule())
    }
}

/// The red "do not drive" notice for a vehicle on a safety hold.
struct HoldBanner: View {
    let vehicle: VehicleInfo

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("DO NOT DRIVE \(vehicle.registration)").font(.subheadline.weight(.bold))
                Text(vehicle.holdReason ?? "This vehicle is on a safety hold. Call your fleet owner.")
                    .font(.footnote)
            }
        } icon: {
            Image(systemName: "exclamationmark.octagon.fill")
        }
        .foregroundStyle(DriverTheme.alert)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(DriverTheme.alertFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Error text under a form.
struct FormError: View {
    let text: String?

    var body: some View {
        if let text {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(DriverTheme.caution)
        }
    }
}

// MARK: - Photos

enum ImageCompressor {
    /// Longest edge 1280 px, JPEG quality 0.6: a readable receipt at around 150–300 KB.
    static func jpeg(from image: UIImage, maxDimension: CGFloat = 1280, quality: CGFloat = 0.6) -> Data? {
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}

/// "Take Photo" or "Choose from Photos", compressed before it is sent.
struct PhotoField: View {
    @Binding var photo: Data?
    var title = "Receipt photo"

    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false

    var body: some View {
        Section {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .frame(maxWidth: .infinity)
                Button("Remove Photo", systemImage: "trash", role: .destructive) {
                    self.photo = nil
                    pickerItem = nil
                }
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button(photo == nil ? "Take Photo" : "Retake Photo", systemImage: "camera.fill") { showCamera = true }
            }
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label("Choose from Photos", systemImage: "photo.on.rectangle")
            }
        } header: {
            Text(title)
        } footer: {
            Text("Photos are shrunk before sending and deleted from the cloud once your owner's app receives them.")
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    photo = ImageCompressor.jpeg(from: image)
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in photo = ImageCompressor.jpeg(from: image) }
                .ignoresSafeArea()
        }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
