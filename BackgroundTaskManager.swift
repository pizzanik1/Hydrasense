//
//  BackgroundTaskManager.swift
//  Real Hydrasense
//
//  Created by Nikhil K on 2/25/26.
//

import BackgroundTasks

final class BackgroundTaskManager {
    static let shared = BackgroundTaskManager()
    private init() {}

    let refreshTaskId = "com.hydrasense.refresh"

    func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskId, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            self.handleAppRefresh(task: task)
        }
        print(" BGTask registered")
    }

    /// Schedule periodic refresh (system decides exact timing)
    func scheduleAppRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60) // ~15 min, not guaranteed

        do {
            try BGTaskScheduler.shared.submit(request)
            print("BGTask scheduled")
        } catch {
            print(" BGTask schedule error:", error)
        }
    }

    /// You’ll set this from ContentView so background refresh can “run the same scoring logic”
    var onRefresh: (() -> Void)?

    private func handleAppRefresh(task: BGAppRefreshTask) {
        // Always reschedule next one
        scheduleAppRefresh()

        task.expirationHandler = {
            print("BGTask expired")
        }

        // Run your app’s refresh work
        onRefresh?()

        // Finish
        task.setTaskCompleted(success: true)
        print(" BGTask completed")
    }
}
