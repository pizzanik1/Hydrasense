import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var healthManager: WatchHealthManager

    var body: some View {
        VStack(spacing: 8) {
            Text("Hydrasense")
                .font(.headline)
            Text(healthManager.status)
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}
