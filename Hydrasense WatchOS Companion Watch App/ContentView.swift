import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var healthManager: WatchHealthManager
    @ObservedObject private var scoreSync = WatchConnectivityManager.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 7) {
                Text("Hydrasense")
                    .font(.headline)
                    .foregroundStyle(.secondary)

                if let score = scoreSync.riskScore {
                    ZStack {
                        Circle()
                            .stroke(riskColor.opacity(0.18), lineWidth: 9)
                        Circle()
                            .trim(from: 0, to: CGFloat(min(max(score, 0), 100)) / 100)
                            .stroke(riskColor, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text("\(score)")
                                .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                                .contentTransition(.numericText())
                            Text("/ 100")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 112, height: 112)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Hydration risk score \(score) out of 100, \(scoreSync.riskLevel)")

                    Text(scoreSync.riskLevel)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(riskColor)

                    if scoreSync.scoreIsSimulator {
                        Text("SIMULATED")
                            .font(.caption2.weight(.bold))
                            .tracking(0.7)
                            .foregroundStyle(.purple)
                    }

                    if let sentAt = scoreSync.scoreSentAt {
                        Text("Last sent \(sentAt.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let sampleDate = scoreSync.scoreSampleDate {
                        Text("Reading from \(sampleDate.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                } else {
                    Image(systemName: "chart.pie")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.secondary)
                        .padding(.top, 12)
                    Text("No score yet")
                        .font(.headline)
                    Text(healthManager.status)
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }

    private var riskColor: Color {
        switch scoreSync.riskLevel.lowercased() {
        case "low": return .green
        case "moderate": return .orange
        case "high": return .red
        default: return .teal
        }
    }
}
