import SwiftUI
import UIKit

// MARK: - Theme
//
// One place for colour, type and spacing so every screen looks the same.
//
// Palette: pastel red, green and orange. Each tone has two shades:
//  • `fill`  — the pastel itself, for backgrounds, tiles and badges.
//  • the tone (`Theme.good`, `.caution`, `.alert`) — a deeper shade of the same hue, for text and icons,
//    so labels stay readable (pastel text on white fails contrast).
//
// Red rule: `Theme.alert` is ONLY for things that need action now — safety holds, overdue or due
// services, expired papers, critical faults. Everything else is green, orange or neutral, and routine
// events go to the Logs tab instead of a banner.

enum Theme {
    // MARK: Tones (text & icons)

    /// Good / done / up to date.
    static let good = dynamic(light: 0x3E9B6E, dark: 0x8FD9B0)
    /// Needs attention soon, but not an alert.
    static let caution = dynamic(light: 0xC9731F, dark: 0xF7BE86)
    /// Alerts only.
    static let alert = dynamic(light: 0xD0504B, dark: 0xF4A3A0)
    /// Informational / neutral accents.
    static let neutral = Color.secondary

    // MARK: Pastel fills (backgrounds)

    static let goodFill = dynamic(light: 0xDDF3E6, dark: 0x1F3A2C)
    static let cautionFill = dynamic(light: 0xFDE8D2, dark: 0x3F2C1B)
    static let alertFill = dynamic(light: 0xFADCDA, dark: 0x45231F)
    static let neutralFill = Color(.tertiarySystemFill)

    /// Card surface and screen background.
    static let surface = Color(.secondarySystemGroupedBackground)
    static let background = Color(.systemGroupedBackground)

    /// Brand accent (buttons, links). The same green in light and dark mode, so white text on it
    /// stays legible on buttons and it still reads as a text colour on dark backgrounds.
    static let accent = Color(UIColor(hex: 0x3E9B6E))

    // MARK: Spacing (4-pt grid)

    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let card: CGFloat = 16
        static let large: CGFloat = 24
    }

    // MARK: Type scale (all rounded; set once at the root with .fontDesign(.rounded))

    enum Font {
        static let largeTitle = SwiftUI.Font.largeTitle.weight(.bold)
        static let title = SwiftUI.Font.title2.weight(.bold)
        static let section = SwiftUI.Font.headline
        static let body = SwiftUI.Font.body
        static let rowTitle = SwiftUI.Font.subheadline.weight(.semibold)
        static let detail = SwiftUI.Font.footnote
        static let caption = SwiftUI.Font.caption
        static let badge = SwiftUI.Font.caption.weight(.semibold)
        static let number = SwiftUI.Font.headline.monospacedDigit()
        static let bigNumber = SwiftUI.Font.title2.weight(.bold).monospacedDigit()
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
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

/// The pastel fill that goes with a tone colour.
extension Color {
    var pastelFill: Color {
        switch self {
        case Theme.good: Theme.goodFill
        case Theme.caution: Theme.cautionFill
        case Theme.alert: Theme.alertFill
        default: self.opacity(0.15)
        }
    }
}

// MARK: - Section header used across scroll views

struct SectionTitle: View {
    let title: String
    var symbol: String? = nil
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(Theme.accent)
            }
            Text(title)
                .font(Theme.Font.section)
            Spacer()
            trailing
        }
    }
}

// MARK: - Vehicle icon
//
// Uses only common SF Symbols. Where two types would share a symbol, a small badge tells them apart
// (snowflake = reefer, drop = tanker, bed = sleeper, bolt = electric…), and the tile colour shows the
// family: orange = goods, green = cars, grey = buses.

struct VehicleIcon: View {
    let type: VehicleType
    var fuel: FuelType? = nil
    var size: CGFloat = 40

    var body: some View {
        let style = VehicleIconStyle(type: type, fuel: fuel)

        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(style.tileFill)
            Image(systemName: SymbolResolver.resolve(style.symbol, fallback: style.fallback))
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(style.tint)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if let badge = style.resolvedBadge {
                Image(systemName: SymbolResolver.resolve(badge, fallback: "circle.fill"))
                    .font(.system(size: max(size * 0.24, 9), weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: max(size * 0.38, 14), height: max(size * 0.38, 14))
                    .background(style.badgeColor, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 1.5))
                    .offset(x: size * 0.1, y: size * 0.1)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(type.rawValue + (fuel.map { ", \($0.rawValue)" } ?? ""))
    }
}

struct VehicleIconStyle {
    enum Family { case goods, car, bus }

    let symbol: String
    let fallback: String
    let badge: String?
    let family: Family

    init(type: VehicleType, fuel: FuelType?) {
        switch type {
        case .miniTruck:
            symbol = "truck.pickup.side.fill"; fallback = "box.truck.fill"; badge = nil; family = .goods
        case .lcv:
            symbol = "box.truck.fill"; fallback = "box.truck.fill"; badge = nil; family = .goods
        case .hcv:
            symbol = "truck.box.fill"; fallback = "box.truck.fill"; badge = nil; family = .goods
        case .trailer:
            symbol = "truck.box.fill"; fallback = "box.truck.fill"; badge = "link"; family = .goods
        case .reefer:
            symbol = "box.truck.fill"; fallback = "box.truck.fill"; badge = "snowflake"; family = .goods
        case .tanker:
            symbol = "truck.box.fill"; fallback = "box.truck.fill"; badge = "drop.fill"; family = .goods
        case .cargoTwoWheeler:
            symbol = "scooter"; fallback = "bicycle"; badge = "shippingbox.fill"; family = .goods
        case .cargoThreeWheeler:
            symbol = "box.truck"; fallback = "shippingbox.fill"; badge = "3.circle.fill"; family = .goods
        case .autoRickshaw:
            symbol = "car.fill"; fallback = "car.fill"; badge = "3.circle.fill"; family = .car
        case .hatchback:
            symbol = "car.fill"; fallback = "car.fill"; badge = nil; family = .car
        case .sedan:
            symbol = "car.side.fill"; fallback = "car.fill"; badge = nil; family = .car
        case .suv:
            symbol = "suv.side.fill"; fallback = "car.fill"; badge = nil; family = .car
        case .muv:
            symbol = "suv.side.fill"; fallback = "car.fill"; badge = "person.2.fill"; family = .car
        case .luxury:
            symbol = "car.side.fill"; fallback = "car.fill"; badge = "star.fill"; family = .car
        case .tempoTraveller:
            symbol = "bus.fill"; fallback = "bus"; badge = nil; family = .bus
        case .miniBus:
            symbol = "bus.fill"; fallback = "bus"; badge = "m.circle.fill"; family = .bus
        case .seaterBus:
            symbol = "bus.doubledecker.fill"; fallback = "bus.fill"; badge = nil; family = .bus
        case .sleeperBus:
            symbol = "bus.doubledecker.fill"; fallback = "bus.fill"; badge = "bed.double.fill"; family = .bus
        }
        // Electric and CNG are worth seeing at a glance; they replace a decorative badge.
        if fuel == .electric {
            badgeOverride = "bolt.fill"
        } else if fuel == .cng && badge == nil {
            badgeOverride = "leaf.fill"
        } else {
            badgeOverride = nil
        }
    }

    private var badgeOverride: String?

    var resolvedBadge: String? { badgeOverride ?? badge }

    var tint: Color {
        switch family {
        case .goods: Theme.caution
        case .car: Theme.good
        case .bus: Color.primary.opacity(0.75)
        }
    }

    var tileFill: Color {
        switch family {
        case .goods: Theme.cautionFill
        case .car: Theme.goodFill
        case .bus: Theme.neutralFill
        }
    }

    var badgeColor: Color {
        switch resolvedBadge {
        case "bolt.fill", "leaf.fill": Theme.good
        default: tint
        }
    }
}

/// Falls back when a symbol isn't available on the running OS, so an icon never renders blank.
nonisolated enum SymbolResolver {
    static func resolve(_ name: String, fallback: String) -> String {
        UIImage(systemName: name) != nil ? name : fallback
    }
}

// MARK: - Appearance

/// Light, dark, or follow the phone's setting. Saved on this device.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "appearanceMode"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Match iPhone"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// Sets the style on every window of the app. Sheets and alerts follow their window.
    static func apply(_ mode: AppearanceMode) {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = mode.interfaceStyle
            }
        }
    }
}

// MARK: - Info button
//
// A small (i) that shows an explanation in a popover, so screens don't carry long footers.

struct InfoButton: View {
    let text: String
    var title: String? = nil
    @State private var isShowing = false

    init(_ text: String, title: String? = nil) {
        self.text = text
        self.title = title
    }

    var body: some View {
        Button {
            isShowing = true
        } label: {
            Image(systemName: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title.map { "About \($0)" } ?? "More information")
        .popover(isPresented: $isShowing) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                if let title {
                    Text(title).font(Theme.Font.rowTitle)
                }
                Text(text)
                    .font(Theme.Font.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Theme.Space.l)
            .frame(idealWidth: 300, maxWidth: 320)
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// A list section header with an optional (i).
struct InfoHeader: View {
    let title: String
    var info: String? = nil

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            Text(title)
            if let info {
                InfoButton(info, title: title)
                    .textCase(nil)
            }
        }
    }
}
