import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Makes QR codes on the device with Core Image. Nothing is sent anywhere to draw them.
enum QRCodeImage {
    static func make(from text: String, scale: CGFloat = 12) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"   // survives a little glare or a cracked screen
        guard let output = filter.outputImage?
            .samplingNearest()
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        else { return nil }
        guard let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// A QR code on a white card, so it scans in dark mode too.
struct QRCodeView: View {
    let text: String

    var body: some View {
        Group {
            if let image = QRCodeImage.make(from: text) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("Sign-in QR code")
            } else {
                Image(systemName: "qrcode")
                    .font(.system(size: 120))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(Theme.Space.l)
        .background(.white, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}
