import SwiftUI

/// The boot animation: a driver walks up, climbs into the truck, the engine starts and the truck
/// drives off, then the FleetPulse name appears. About three seconds; tap anywhere to skip.
/// With Reduce Motion on, it simply fades the name in.
struct IntroAnimationView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// SF Symbols draw `truck.box.fill` with its cab on the right. If a future symbol set flips it,
    /// change this to false and the truck will still drive cab-first.
    private let truckFacesRight = true

    @State private var driverOffset: CGFloat = -260
    @State private var driverVisible = true
    @State private var driverStep = false
    @State private var truckOffset: CGFloat = 40
    @State private var truckLift: CGFloat = 0
    @State private var engineOn = false
    @State private var roadShift: CGFloat = 0
    @State private var showTitle = false
    @State private var finished = false

    var body: some View {
        GeometryReader { geo in
            let roadTop = geo.size.height * 0.66

            ZStack {
                // Sky
                LinearGradient(colors: [Theme.goodFill, Theme.cautionFill], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                Circle()
                    .fill(Theme.cautionFill)
                    .overlay(Circle().fill(Color.white.opacity(0.35)).padding(18))
                    .frame(width: 120, height: 120)
                    .position(x: geo.size.width * 0.78, y: geo.size.height * 0.2)

                // Road
                VStack(spacing: 0) {
                    Spacer().frame(height: roadTop)
                    ZStack(alignment: .top) {
                        Rectangle().fill(Color(white: 0.32))
                        laneDashes(width: geo.size.width)
                            .offset(x: -roadShift)
                            .padding(.top, 46)
                    }
                }
                .ignoresSafeArea(edges: .bottom)

                // Truck
                ZStack {
                    exhaust
                        .offset(x: truckFacesRight ? -82 : 82, y: 26)
                    Image(systemName: "truck.box.fill")
                        .font(.system(size: 110, weight: .regular))
                        .foregroundStyle(Theme.caution)
                        .scaleEffect(x: truckFacesRight ? 1 : -1, y: 1)
                    if engineOn {
                        Circle()
                            .fill(Color.yellow.opacity(0.55))
                            .frame(width: 22, height: 22)
                            .blur(radius: 6)
                            .offset(x: 56, y: 20)
                            .transition(.opacity)
                    }
                }
                .offset(x: truckOffset, y: truckLift)
                .position(x: geo.size.width / 2, y: roadTop - 44)

                // Driver
                if driverVisible {
                    Image(systemName: driverStep ? "figure.walk" : "figure.stand")
                        .font(.system(size: 46, weight: .semibold))
                        .foregroundStyle(Theme.good)
                        .offset(x: driverOffset)
                        .position(x: geo.size.width / 2, y: roadTop - 26)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }

                // Title
                VStack(spacing: Theme.Space.s) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(Theme.accent)
                    Text("FleetPulse")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                    Text("Routine maintenance, made routine.")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .opacity(showTitle ? 1 : 0)
                .scaleEffect(showTitle ? 1 : 0.92)
                .position(x: geo.size.width / 2, y: geo.size.height * 0.36)

                VStack {
                    Spacer()
                    Text("Tap to skip")
                        .font(Theme.Font.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.bottom, Theme.Space.xl)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { finish() }
            .task { await run(width: geo.size.width) }
        }
        .fontDesign(.rounded)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("FleetPulse")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Double-tap to continue")
    }

    // MARK: Pieces

    private func laneDashes(width: CGFloat) -> some View {
        HStack(spacing: 28) {
            ForEach(0..<Int(width / 52) + 12, id: \.self) { _ in
                Capsule()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 24, height: 6)
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private var exhaust: some View {
        HStack(spacing: 4) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(Color.white.opacity(0.7))
                    .frame(width: CGFloat(10 + index * 5))
                    .scaleEffect(engineOn ? 1.25 : 0.2)
                    .opacity(engineOn ? 0.9 - Double(index) * 0.25 : 0)
                    .animation(
                        engineOn ? .easeOut(duration: 0.6).repeatForever(autoreverses: true).delay(Double(index) * 0.12) : .default,
                        value: engineOn
                    )
            }
        }
        .scaleEffect(x: truckFacesRight ? -1 : 1)
    }

    // MARK: Timeline

    private func run(width: CGFloat) async {
        if reduceMotion {
            driverVisible = false
            withAnimation(.easeOut(duration: 0.4)) { showTitle = true }
            try? await Task.sleep(for: .seconds(1.2))
            finish()
            return
        }

        // 1. Driver walks to the cab door.
        driverOffset = -width / 2 - 40
        let doorX = truckOffset + (truckFacesRight ? 30 : -30)
        driverStep = true
        withAnimation(.easeInOut(duration: 1.1)) { driverOffset = doorX }
        try? await Task.sleep(for: .seconds(1.1))
        guard !finished else { return }

        // 2. Climbs in; the cab dips.
        driverStep = false
        withAnimation(.easeIn(duration: 0.25)) { driverVisible = false }
        withAnimation(.spring(duration: 0.25, bounce: 0.6)) { truckLift = 5 }
        try? await Task.sleep(for: .seconds(0.25))
        withAnimation(.spring(duration: 0.3, bounce: 0.5)) { truckLift = 0 }
        guard !finished else { return }

        // 3. Engine on.
        withAnimation(.easeIn(duration: 0.2)) { engineOn = true }
        try? await Task.sleep(for: .seconds(0.45))
        guard !finished else { return }

        // 4. Drives off while the road scrolls.
        let exit = (width / 2 + 160) * (truckFacesRight ? 1 : -1)
        withAnimation(.easeIn(duration: 1.0)) {
            truckOffset = exit
            roadShift = 52 * 6
        }
        try? await Task.sleep(for: .seconds(0.55))
        withAnimation(.spring(duration: 0.6, bounce: 0.3)) { showTitle = true }
        try? await Task.sleep(for: .seconds(1.1))
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinish()
    }
}

#Preview {
    IntroAnimationView {}
}
