import SwiftUI
import SwiftData

// MARK: - Feature slides

struct FeatureSlide: Identifiable {
    let id: Int
    let symbol: String
    let title: String
    let detail: String
    let tint: Color
    let fill: Color

    static let all: [FeatureSlide] = [
        FeatureSlide(id: 0, symbol: "wrench.and.screwdriver.fill", title: "Every service, on time",
                     detail: "Oil, filters, brakes and tyres for each vehicle, with what's due next and when.",
                     tint: Theme.good, fill: Theme.goodFill),
        FeatureSlide(id: 1, symbol: "doc.viewfinder", title: "Scan bills, skip typing",
                     detail: "Point the camera at a fuel receipt or workshop invoice and the fields fill themselves.",
                     tint: Theme.caution, fill: Theme.cautionFill),
        FeatureSlide(id: 2, symbol: "truck.box.fill", title: "Your whole fleet",
                     detail: "Trucks, cabs and buses with their papers, crew and trips in one place.",
                     tint: Theme.caution, fill: Theme.cautionFill),
        FeatureSlide(id: 3, symbol: "chart.bar.doc.horizontal.fill", title: "Clear reports",
                     detail: "Vehicle-wise service history and profit reports, ready as Excel or PDF.",
                     tint: Theme.good, fill: Theme.goodFill)
    ]
}

/// Auto-advancing carousel used on the welcome and login screens.
struct FeatureSlidesView: View {
    var height: CGFloat = 300
    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TabView(selection: $index) {
            ForEach(FeatureSlide.all) { slide in
                VStack(spacing: Theme.Space.l) {
                    Image(systemName: slide.symbol)
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(slide.tint)
                        .frame(width: 96, height: 96)
                        .background(slide.fill, in: Circle())
                    Text(slide.title)
                        .font(Theme.Font.title)
                        .multilineTextAlignment(.center)
                    Text(slide.detail)
                        .font(Theme.Font.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Theme.Space.xl)
                }
                .padding(.bottom, Theme.Space.xxl)
                .tag(slide.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .frame(height: height)
        .task(id: index) {
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(4))
            withAnimation(.easeInOut) { index = (index + 1) % FeatureSlide.all.count }
        }
    }
}

// MARK: - Welcome (no company on this device yet)

struct WelcomeView: View {
    @Environment(AppSession.self) private var session
    @State private var showSignUp = false

    var body: some View {
        Group {
            if showSignUp {
                SignUpFlowView(onCancel: {
                    withAnimation(.spring(duration: 0.4)) { showSignUp = false }
                })
                .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                landing
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .onAppear {
            if session.wantsSignUp {
                showSignUp = true
                session.wantsSignUp = false
            }
        }
    }

    private var landing: some View {
        VStack(spacing: Theme.Space.l) {
            Spacer(minLength: Theme.Space.l)

            HStack(spacing: Theme.Space.s) {
                Image(systemName: "waveform.path.ecg")
                    .foregroundStyle(Theme.accent)
                Text("FleetPulse")
            }
            .font(Theme.Font.title)

            FeatureSlidesView(height: 340)

            VStack(spacing: Theme.Space.m) {
                Button {
                    withAnimation(.spring(duration: 0.4)) { showSignUp = true }
                } label: {
                    Text("Create Company Account")
                        .font(Theme.Font.section)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    session.enterGuest()
                } label: {
                    Label("Explore as Guest", systemImage: "eye")
                        .font(Theme.Font.section)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Text("Guests see a read-only demo fleet. Nothing is saved.")
                    .font(Theme.Font.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, Theme.Space.xl)

            Spacer(minLength: Theme.Space.l)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }
}

#Preview("Welcome") {
    WelcomeView()
        .modelContainer(SampleData.emptyPreviewContainer)
        .environment(AppSession())
}
