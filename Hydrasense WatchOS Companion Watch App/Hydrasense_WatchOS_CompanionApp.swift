import SwiftUI

@main
struct Hydrasense_WatchOS_Companion_Watch_AppApp: App {
    @StateObject private var healthManager = WatchHealthManager()

    init() {
        WatchConnectivityManager.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(healthManager)
                .task {
                    try? await healthManager.requestAuthorization()
                }
        }
    }
}
