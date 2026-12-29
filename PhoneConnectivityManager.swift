import Foundation
import WatchConnectivity

// Payload model matching VitalSample shape used in the app
private struct VitalSamplePayload: Codable {
    let timestamp: TimeInterval // seconds since 1970
    let heartRateBPM: Double
    let hrvMS: Double
    let restingHeartRateBPM: Double
}

// Simple codec helpers
private enum VitalCodec {
    static func decode(from dict: [String: Any]) -> VitalSample? {
        guard let ts = dict["timestamp"] as? TimeInterval,
              let hr = dict["heartRateBPM"] as? Double,
              let hrv = dict["hrvMS"] as? Double,
              let rhr = dict["restingHeartRateBPM"] as? Double else { return nil }
        return VitalSample(timestamp: Date(timeIntervalSince1970: ts), heartRateBPM: hr, hrvMS: hrv, restingHeartRateBPM: rhr)
    }

    static func encode(_ s: VitalSample) -> [String: Any] {
        [
            "timestamp": s.timestamp.timeIntervalSince1970,
            "heartRateBPM": s.heartRateBPM,
            "hrvMS": s.hrvMS,
            "restingHeartRateBPM": s.restingHeartRateBPM
        ]
    }
}

final class PhoneConnectivityManager: NSObject, WCSessionDelegate {
    static let shared = PhoneConnectivityManager()
    private let latestRiskContextKey = "HydrasenseLatestWatchRiskContext"
    private var pendingRiskContext: [String: Any]?
    private var latestRiskContext: [String: Any]? {
        get { UserDefaults.standard.dictionary(forKey: latestRiskContextKey) }
        set { UserDefaults.standard.set(newValue, forKey: latestRiskContextKey) }
    }

    private override init() { super.init() }

    func activate() {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        s.delegate = self
        s.activate()
    }

    func sendRiskScore(score: Int, riskLevel: String, sampleDate: Date, isSimulator: Bool = false) {
        sendRiskContext([
            "type": "riskScore",
            "hasScore": true,
            "score": score,
            "riskLevel": riskLevel,
            "sampleTimestamp": sampleDate.timeIntervalSince1970,
            "sentAt": Date().timeIntervalSince1970,
            "isSimulator": isSimulator
        ])
    }

    func clearRiskScore(isSimulator: Bool = false) {
        sendRiskContext([
            "type": "riskScore",
            "hasScore": false,
            "sentAt": Date().timeIntervalSince1970,
            "isSimulator": isSimulator
        ])
    }

    private func sendRiskContext(_ context: [String: Any]) {
        if context["type"] as? String == "riskScore" {
            latestRiskContext = context
        }
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            pendingRiskContext = context
            if session.activationState == .notActivated { session.activate() }
            return
        }
        do {
            try session.updateApplicationContext(context)
            pendingRiskContext = nil
            if session.isReachable {
                session.sendMessage(context, replyHandler: nil) { error in
                    print("Could not immediately send Watch risk score:", error.localizedDescription)
                }
            }
        } catch {
            pendingRiskContext = context
            print("Could not update Watch risk score:", error.localizedDescription)
        }
    }

    // MARK: - WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let error { print("WC activation error:", error.localizedDescription) }
        guard error == nil, activationState == .activated else { return }
        if let pendingRiskContext {
            sendRiskContext(pendingRiskContext)
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }

    func session(_ session: WCSession, didReceiveMessage message: [String : Any]) {
        if message["type"] as? String == "riskScoreRequest" {
            if let latestRiskContext {
                sendRiskContext(latestRiskContext)
            }
            return
        }
        handleIncoming(dict: message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String : Any] = [:]) {
        handleIncoming(dict: userInfo)
    }

    // MARK: - Handling

    private func handleIncoming(dict: [String: Any]) {
        guard let sample = VitalCodec.decode(from: dict) else { return }

        // Update the latest-sample store used by HealthDataLogger
        HealthDataLogger.shared.updateLatest(sample: sample)

        // Broadcast to existing observers so UI/refreshNow() path runs
        NotificationCenter.default.post(name: .hydrasenseHealthKitUpdate, object: nil)
    }
}

// Convenience Notification.Name extension if not already present elsewhere
extension Notification.Name {
    static let hydrasenseWatchVitalUpdate = Notification.Name("hydrasenseWatchVitalUpdate")
}
