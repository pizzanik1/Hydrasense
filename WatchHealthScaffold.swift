import Foundation
import HealthKit
import WatchConnectivity
import Combine

struct WatchVitalSample: Codable {
    let timestamp: TimeInterval
    let heartRateBPM: Double
    let hrvMS: Double
    let restingHeartRateBPM: Double
    let stepCount: Double?
    let activeEnergyKcal: Double?

    func asDictionary() -> [String: Any] {
        var payload: [String: Any] = ["timestamp": timestamp, "heartRateBPM": heartRateBPM, "hrvMS": hrvMS, "restingHeartRateBPM": restingHeartRateBPM]
        if let stepCount { payload["stepCount"] = stepCount }
        if let activeEnergyKcal { payload["activeEnergyKcal"] = activeEnergyKcal }
        return payload
    }
}

final class WatchConnectivityManager: NSObject, WCSessionDelegate {
    static let shared = WatchConnectivityManager()
    private var queuedPayload: [String: Any]?
    private override init() { super.init() }
    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    func send(_ payload: WatchVitalSample) {
        guard WCSession.isSupported() else { return }
        queuedPayload = payload.asDictionary()
        flushQueuedPayload()
    }
    private func flushQueuedPayload() {
        let session = WCSession.default
        guard session.activationState == .activated, let message = queuedPayload else { return }
        queuedPayload = nil
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil) { [weak self] _ in
                guard let self else { return }
                if session.activationState == .activated {
                    session.transferUserInfo(message)
                } else {
                    self.queuedPayload = message
                }
            }
        } else {
            session.transferUserInfo(message)
        }
    }
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if error == nil { flushQueuedPayload() }
    }
    func sessionReachabilityDidChange(_ session: WCSession) { }
}

@MainActor
final class WatchHealthManager: NSObject, ObservableObject {
    @Published private(set) var status = "Health data not started"
    private let store = HKHealthStore()
    private var queries: [HKQuantityTypeIdentifier: HKAnchoredObjectQuery] = [:]
    private var anchors: [HKQuantityTypeIdentifier: HKQueryAnchor] = [:]
    private var latest: [HKQuantityTypeIdentifier: (value: Double, date: Date)] = [:]
    private let identifiers: [HKQuantityTypeIdentifier] = [.heartRate, .heartRateVariabilitySDNN, .restingHeartRate, .stepCount, .activeEnergyBurned]

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { status = "Health data is unavailable"; return }
        let types = identifiers.compactMap(HKObjectType.quantityType(forIdentifier:))
        try await store.requestAuthorization(toShare: [], read: Set(types))
        for type in types { try await store.enableBackgroundDelivery(for: type, frequency: .immediate) }
        status = "Listening for Health updates"
        startQueries()
    }

    private func startQueries() {
        for identifier in identifiers where queries[identifier] == nil {
            guard let type = HKObjectType.quantityType(forIdentifier: identifier) else { continue }
            let query = HKAnchoredObjectQuery(type: type, predicate: nil, anchor: anchors[identifier], limit: HKObjectQueryNoLimit) { [weak self] _, samples, _, newAnchor, error in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if error == nil { self.anchors[identifier] = newAnchor }
                    self.consume(samples, for: identifier)
                }
            }
            query.updateHandler = { [weak self] _, samples, _, newAnchor, error in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if error == nil { self.anchors[identifier] = newAnchor }
                    self.consume(samples, for: identifier)
                }
            }
            queries[identifier] = query
            store.execute(query)
        }
    }

    private func consume(_ samples: [HKSample]?, for identifier: HKQuantityTypeIdentifier) {
        guard let samples = samples as? [HKQuantitySample] else { return }
        for sample in samples {
            let value: Double
            switch identifier {
            case .heartRate, .restingHeartRate: value = sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
            case .heartRateVariabilitySDNN: value = sample.quantity.doubleValue(for: .second()) * 1_000
            case .stepCount: value = sample.quantity.doubleValue(for: .count())
            case .activeEnergyBurned: value = sample.quantity.doubleValue(for: .kilocalorie())
            default: continue
            }
            if latest[identifier].map({ $0.date >= sample.endDate }) != true { latest[identifier] = (value, sample.endDate) }
        }
        sendLatestIfPossible()
    }

    private func sendLatestIfPossible() {
        guard let hr = latest[.heartRate],
              let hrv = latest[.heartRateVariabilitySDNN],
              let restingHeartRate = latest[.restingHeartRate] else { return }
        let age = Date().timeIntervalSince(hr.date)
        guard (0...120).contains(age) else {
            status = "Waiting for a recent heart-rate sample"
            return
        }
        let sample = WatchVitalSample(
            timestamp: hr.date.timeIntervalSince1970,
            heartRateBPM: hr.value,
            hrvMS: hrv.value,
            restingHeartRateBPM: restingHeartRate.value,
            stepCount: latest[.stepCount]?.value,
            activeEnergyKcal: latest[.activeEnergyBurned]?.value
        )
        WatchConnectivityManager.shared.send(sample)
        status = "Last sent \(Date(timeIntervalSince1970: sample.timestamp).formatted(date: .omitted, time: .shortened))"
    }
}
