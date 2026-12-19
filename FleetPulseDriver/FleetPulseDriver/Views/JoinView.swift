import SwiftUI

/// First screen: sign in with the owner's QR (or a link the owner sent).
struct JoinView: View {
    @Binding var externalError: String?
    @Environment(DriverStore.self) private var store
    @State private var showScanner = false
    @State private var isJoining = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Spacer(minLength: 40)

                ZStack {
                    Circle()
                        .fill(DriverTheme.goodFill)
                        .frame(width: 120, height: 120)
                    Image(systemName: "steeringwheel")
                        .font(.system(size: 54, weight: .semibold))
                        .foregroundStyle(DriverTheme.good)
                }

                VStack(spacing: 8) {
                    Text("FleetPulse Driver")
                        .font(.largeTitle.weight(.bold))
                    Text("See your trips, send fuel and bills, and report problems to your fleet owner.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if let reason = store.signedOutReason {
                    Label(reason, systemImage: "person.crop.circle.badge.xmark")
                        .font(.footnote)
                        .foregroundStyle(DriverTheme.caution)
                        .card()
                }

                VStack(spacing: 12) {
                    Button {
                        showScanner = true
                    } label: {
                        Label("Scan Sign-in QR", systemImage: "qrcode.viewfinder")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    PasteButton(payloadType: String.self) { strings in
                        guard let text = strings.first else { return }
                        join(text)
                    }
                    .labelStyle(.titleAndIcon)
                    .buttonBorderShape(.capsule)

                    Text("Got the link on WhatsApp instead? Copy it, then tap Paste.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if isJoining {
                    ProgressView("Signing in…")
                }
                FormError(text: error ?? externalError)

                VStack(alignment: .leading, spacing: 10) {
                    Label("Ask your fleet owner to open your profile in FleetPulse and tap Show Sign-in QR.", systemImage: "1.circle.fill")
                    Label("Each QR works once, for 48 hours.", systemImage: "2.circle.fill")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .card()
            }
            .padding(24)
        }
        .background(DriverTheme.background)
        .fullScreenCover(isPresented: $showScanner) {
            QRScannerSheet { code in join(code) }
        }
    }

    private func join(_ text: String) {
        isJoining = true
        error = nil
        externalError = nil
        Task {
            do {
                try await store.join(with: text)
            } catch {
                self.error = error.localizedDescription
            }
            isJoining = false
        }
    }
}
