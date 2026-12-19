import SwiftUI

// MARK: - Presentation helpers for the Vehicle Vital Score

extension VitalStatus {
    var color: Color {
        switch self {
        // Scores are guidance, not alerts, so they never use alert red.
        case .good: Theme.good
        case .monitor: Theme.good
        case .attention: Theme.caution
        case .highRisk: Theme.caution
        case .insufficient: .secondary
        }
    }
}

extension ServiceStatus {
    var color: Color {
        switch self {
        // Due and overdue are alerts (red). Approaching and urgent are reminders and go to Logs.
        case .normal: .secondary
        case .approaching: Theme.good
        case .urgent: Theme.caution
        case .due: Theme.alert
        case .overdue: Theme.alert
        }
    }

    var symbol: String {
        switch self {
        case .normal: "checkmark.circle"
        case .approaching: "clock"
        case .urgent: "exclamationmark.circle.fill"
        case .due: "exclamationmark.triangle.fill"
        // The red octagon is reserved for safety holds, so overdue uses a clock with a warning.
        case .overdue: SymbolResolver.resolve("clock.badge.exclamationmark.fill", fallback: "exclamationmark.triangle.fill")
        }
    }
}

extension EvidenceLevel {
    var color: Color {
        switch self {
        case .driverEntered: .secondary
        case .receiptSupported: Theme.good
        case .ownerVerified, .mechanicVerified: Theme.good
        }
    }
}

/// Score ring. Shows "—" with a dashed track when there isn't enough data, and a small "P" when provisional.
struct VitalScoreRing: View {
    let result: VitalScoreResult?
    var size: CGFloat = 44

    var body: some View {
        let lineWidth = max(size * 0.1, 3)
        let score = result?.score

        ZStack {
            Circle()
                .stroke(Color(.systemFill), style: StrokeStyle(lineWidth: lineWidth, dash: score == nil ? [3, 3] : []))

            if let score, let result {
                Circle()
                    .trim(from: 0, to: CGFloat(min(max(score, 0), 100)) / 100)
                    .stroke(result.status.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            Text(score.map { "\($0)" } ?? "—")
                .font(.system(size: size * 0.32, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(score == nil ? Color.secondary : Color.primary)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if result?.confidence == .provisional {
                Text("P")
                    .font(.system(size: max(size * 0.22, 8), weight: .bold))
                    .foregroundStyle(.white)
                    .padding(2)
                    .background(Theme.caution, in: Circle())
                    .offset(x: 2, y: 2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let result, let score = result.score else { return "Vital score: insufficient data" }
        return "Vital score \(score) out of 100, \(result.status.title)\(result.isProvisional ? ", provisional" : "")"
    }
}
