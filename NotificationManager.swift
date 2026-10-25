//
//  NotificationManager.swift
//  Real Hydrasense
//

import Foundation
import UserNotifications

final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {

    static let shared = NotificationManager()
    private override init() { super.init() }

    /// Call ONCE at app launch
    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error {
                print("🔔 Notification permission error:", error)
            } else {
                print("🔔 Notifications granted:", granted)
            }
        }
    }

    func sendDehydrationAlert(score: Int, level: HydrationRiskLevel) {
        let content = UNMutableNotificationContent()
        content.title = "HydraSense"
        content.body = "Dehydration risk is \(level.rawValue) (score \(score)). Drink water."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "hydrasense.dehydration.\(Date().timeIntervalSince1970)",
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("🔔 Notification add error:", error)
            } else {
                print("🔔 Notification scheduled:", request.identifier)
            }
        }
    }

    // Show banner while app is open
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .sound, .badge])
        } else {
            completionHandler([.alert, .sound, .badge])
        }
    }
}
