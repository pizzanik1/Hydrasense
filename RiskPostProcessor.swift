//
//  RiskPostProcessor.swift
//  Real Hydrasense
//
//  Created by Nikhil K on 2/26/26.
//

import Foundation

// MARK: - Small helpers

private struct EMA {
    var alpha: Double
    private(set) var value: Double?

    init(alpha: Double) { self.alpha = alpha }

    mutating func update(_ x: Double) -> Double {
        if let v = value {
            let next = (alpha * x) + ((1.0 - alpha) * v)
            value = next
            return next
        } else {
            value = x
            return x
        }
    }

    mutating func reset() { value = nil }
}

private struct RollingWindow {
    let size: Int
    private(set) var items: [Double] = []

    init(size: Int) { self.size = max(1, size) }

    mutating func add(_ x: Double) {
        items.append(x)
        if items.count > size { items.removeFirst(items.count - size) }
    }

    func median() -> Double? {
        guard !items.isEmpty else { return nil }
        let sorted = items.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 0 {
            return (sorted[mid - 1] + sorted[mid]) / 2.0
        } else {
            return sorted[mid]
        }
    }

    mutating func reset() { items.removeAll() }
}

// MARK: - Risk Post-Processor
// Takes your *raw* HydrationRisk + VitalSample and returns a more stable / accurate score.

struct RiskPostProcessor {

    // Tune knobs (safe defaults)
    var minSecondsBetweenAcceptedSamples: TimeInterval = 8         // ignore too-frequent updates
    var requireHighPersistenceCount: Int = 2                       // need N highs in a row before "High"
    var outlierZCap: Double = 3.5                                  // drop 1-sample extreme outliers (z-like cap)
    var hrSpikePerMinuteGate: Double = 20                          // big HR ramp suggests movement

    // Smoothers
    private var hrEMA  = EMA(alpha: 0.25)   // smaller alpha = smoother
    private var hrvEMA = EMA(alpha: 0.25)
    private var rhrEMA = EMA(alpha: 0.25)
    private var scoreEMA = EMA(alpha: 0.20)

    // Rolling windows (for median/outlier checks)
    private var hrWin  = RollingWindow(size: 5)
    private var hrvWin = RollingWindow(size: 5)
    private var rhrWin = RollingWindow(size: 5)

    // Persistence tracking
    private(set) var consecutiveHigh: Int = 0
    private var lastAcceptedSampleTime: Date?
    private var lastHRValue: Double?

    mutating func reset() {
        hrEMA.reset(); hrvEMA.reset(); rhrEMA.reset(); scoreEMA.reset()
        hrWin.reset(); hrvWin.reset(); rhrWin.reset()
        consecutiveHigh = 0
        lastAcceptedSampleTime = nil
        lastHRValue = nil
    }

    mutating func process(raw: HydrationRisk, sample: VitalSample) -> HydrationRisk {

        // 1) Too-frequent sample gating (prevents UI + scoring churn)
        if let last = lastAcceptedSampleTime {
            if sample.timestamp.timeIntervalSince(last) < minSecondsBetweenAcceptedSamples {
                return raw // keep raw; don’t advance filters
            }
        }
        lastAcceptedSampleTime = sample.timestamp

        // 2) Median-based outlier rejection for each vital
        // Add to windows first
        hrWin.add(sample.heartRateBPM)
        hrvWin.add(sample.hrvMS)
        rhrWin.add(sample.restingHeartRateBPM)

        func isOutlier(current: Double, median: Double) -> Bool {
            // Simple robust rule: if it’s way off the median, treat as outlier
            // (works without needing stddev)
            let diff = abs(current - median)
            // dynamic tolerance: 25% of median + small constant
            let tol = (0.25 * max(1.0, abs(median))) + 5.0
            return diff > tol
        }

        var hr = sample.heartRateBPM
        var hrv = sample.hrvMS
        var rhr = sample.restingHeartRateBPM

        if let m = hrWin.median(), isOutlier(current: hr, median: m) { hr = m }
        if let m = hrvWin.median(), isOutlier(current: hrv, median: m) { hrv = m }
        if let m = rhrWin.median(), isOutlier(current: rhr, median: m) { rhr = m }

        // 3) EMA smooth vitals (reduces random spikes)
        let hrS  = hrEMA.update(hr)
        let hrvS = hrvEMA.update(hrv)
        let rhrS = rhrEMA.update(rhr)

        // 4) Movement / posture gate using HR slope:
        // if HR is rising very fast, reduce score impact (likely activity, not dehydration)
        var movementLikely = false
        if let lastHR = lastHRValue {
            let dt = max(1.0, sample.timestamp.timeIntervalSince(lastAcceptedSampleTime ?? sample.timestamp))
            // NOTE: dt above may be ~0 if timestamps are same; guard with max(1.0)
            let bpmPerMin = abs(hrS - lastHR) * (60.0 / dt)
            if bpmPerMin >= hrSpikePerMinuteGate {
                movementLikely = true
            }
        }
        lastHRValue = hrS

        // 5) Smooth the final score (stability)
        var s = Double(raw.score0to100)
        if movementLikely {
            // dampen the score when movement is likely
            s = min(s, 60.0)
        }
        let smoothedScore = scoreEMA.update(s)
        let finalScore = Int(smoothedScore.rounded())

        // 6) Persistence requirement for HIGH (reduces false alarms)
        var level = raw.level
        if finalScore >= 70 {
            consecutiveHigh += 1
            if consecutiveHigh < requireHighPersistenceCount {
                // temporarily downgrade until it persists
                level = .moderate
            } else {
                level = .high
            }
        } else {
            consecutiveHigh = 0
            if finalScore < 35 { level = .low }
            else { level = .moderate }
        }

        let details = (raw.details ?? "") + " | post:scoreEma=\(String(format: "%.1f", smoothedScore)) hrEma=\(String(format: "%.1f", hrS)) hrvEma=\(String(format: "%.1f", hrvS)) rhrEma=\(String(format: "%.1f", rhrS)) move=\(movementLikely)"

        return HydrationRisk(score0to100: finalScore, level: level, details: details)
    }
}

