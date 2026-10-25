import Foundation

// MARK: - Baseline stats (mean + standard deviation) built incrementally
struct RunningStats: Codable {
    private(set) var n: Int = 0
    private(set) var mean: Double = 0
    private(set) var m2: Double = 0   // sum of squares of differences from the current mean

    mutating func add(_ x: Double) {
        n += 1
        let delta = x - mean
        mean += delta / Double(n)
        let delta2 = x - mean
        m2 += delta * delta2
    }

    var variance: Double {
        guard n > 1 else { return 0 }
        return m2 / Double(n - 1)
    }

    var std: Double {
        let v = variance
        return v > 0 ? sqrt(v) : 0
    }

    func zScore(_ x: Double) -> Double {
        let s = std
        guard n >= 50, s > 1e-9 else { return 0 } // avoid noisy early baseline
        return (x - mean) / s
    }
}

// MARK: - What we track each sample
struct VitalSample {
    let timestamp: Date
    let heartRateBPM: Double
    let hrvMS: Double
    let restingHeartRateBPM: Double
}

// MARK: - Risk result
enum HydrationRiskLevel: String, Codable {
    case low = "Low"
    case moderate = "Moderate"
    case high = "High"
}

struct HydrationRisk {
    let score0to100: Int
    let level: HydrationRiskLevel
    let details: String?   // <- optional now
}

// MARK: - Baseline model (personalized)
struct HydrationBaseline: Codable {
    var hr = RunningStats()
    var hrv = RunningStats()
    var rhr = RunningStats()

    mutating func add(sample: VitalSample) {
        hr.add(sample.heartRateBPM)
        hrv.add(sample.hrvMS)
        rhr.add(sample.restingHeartRateBPM)
    }

    var isReady: Bool {
        // you can tune this; for simulator testing, 50 samples is fine
        return min(hr.n, hrv.n, rhr.n) >= 50
    }
}

// MARK: - Risk scorer (the "AI logic")
final class HydrationRiskScorer {

    /// Set `includeDetails` to true ONLY when debugging (simulator or dev builds).
    func score(sample: VitalSample, baseline: HydrationBaseline, includeDetails: Bool = false) -> HydrationRisk {

        let zHR  = baseline.hr.zScore(sample.heartRateBPM)
        let zHRV = baseline.hrv.zScore(sample.hrvMS)
        let zRHR = baseline.rhr.zScore(sample.restingHeartRateBPM)

        let hrBad  = max(0.0, zHR)
        let hrvBad = max(0.0, -zHRV)
        let rhrBad = max(0.0, zRHR)

        func softenSmall(_ x: Double, threshold: Double, factor: Double) -> Double {
            x < threshold ? x * factor : x
        }

        var hrAdj = hrBad
        hrAdj = softenSmall(hrAdj, threshold: 0.60, factor: 0.35)

        let hrvFlag = hrvBad >= 0.65
        let rhrFlag = rhrBad >= 0.65
        let hrIsLikelyNoise = (hrAdj >= 0.80) && (!hrvFlag && !rhrFlag)
        if hrIsLikelyNoise { hrAdj *= 0.45 }

        hrAdj = min(hrAdj, 2.25)

        let wHR  = 0.28
        let wHRV = 0.38
        let wRHR = 0.34

        let riskRaw = (wHR * hrAdj) + (wHRV * hrvBad) + (wRHR * rhrBad)

        let scaled = min(max(riskRaw / 2.4, 0.0), 1.0)
        let score = Int((scaled * 100.0).rounded())

        let level: HydrationRiskLevel = (score < 35) ? .low : (score < 70 ? .moderate : .high)

        let details: String? = includeDetails
            ? "zHR=\(fmt(zHR)), zHRV=\(fmt(zHRV)), zRHR=\(fmt(zRHR)) | hrAdj=\(fmt(hrAdj)), hrvBad=\(fmt(hrvBad)), rhrBad=\(fmt(rhrBad))"
            : nil

        return HydrationRisk(score0to100: score, level: level, details: details)
    }

    private func fmt(_ x: Double) -> String { String(format: "%.2f", x) }
}

// MARK: - Simulator data generator
enum SimMode {
    case hydrated
    case dehydrationLike
}

final class SimulatorVitalsGenerator {

    private var t: Int = 0

    func next(mode: SimMode) -> VitalSample {
        t += 1

        // Baseline-ish values
        var hr  = 68.0 + noise(2.0)
        var hrv = 65.0 + noise(6.0)
        var rhr = 58.0 + noise(1.5)

        // Dehydration-like shift: HR up, HRV down, RHR slightly up
        if mode == .dehydrationLike {
            hr  += 10.0 + noise(2.5)
            hrv -= 15.0 + noise(5.0)
            rhr += 4.0  + noise(1.5)
        }

        return VitalSample(
            timestamp: Date(),
            heartRateBPM: max(40, hr),
            hrvMS: max(10, hrv),
            restingHeartRateBPM: max(35, rhr)
        )
    }

    private func noise(_ amp: Double) -> Double {
        Double.random(in: -amp...amp)
    }
}
// MARK: - Periodic console logger (every 5 minutes)
final class HealthDataLogger {
    static let shared = HealthDataLogger()

    private var timer: Timer?

    // Produces the latest sample on demand (e.g., from HealthKit pipeline or simulator)
    private var sampleProvider: (() -> VitalSample)?

    // Optional: provide baseline and scorer to also print a risk score
    private var baselineProvider: (() -> HydrationBaseline)?
    private var scorer: HydrationRiskScorer?

    private init() {}

    /// Start logging every 3 minutes.
    /// - Parameters:
    ///   - sampleProvider: Closure returning the most recent `VitalSample`.
    ///   - baselineProvider: Optional closure returning current `HydrationBaseline` (to compute risk).
    ///   - scorer: Optional `HydrationRiskScorer` used with `baselineProvider` to compute risk.
    func start(sampleProvider: @escaping () -> VitalSample,
               baselineProvider: (() -> HydrationBaseline)? = nil,
               scorer: HydrationRiskScorer? = nil) {
        self.sampleProvider = sampleProvider
        self.baselineProvider = baselineProvider
        self.scorer = scorer

        timer?.invalidate()
        // Fire immediately, then every 1 minute (60 seconds)
        let t = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            self?.logOnce()
        }
        self.timer = t
        // Also log right away so you see output without waiting 3 minutes
        logOnce()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
    
    /// Log the latest sample immediately once (useful from observers/BG tasks)
    func logLatestNow() {
        logOnce()
    }

    private func logOnce() {
        guard let sample = sampleProvider?() else { return }

        // Suppress initial zeroed placeholder sample
        if sample.heartRateBPM == 0 && sample.hrvMS == 0 && sample.restingHeartRateBPM == 0 {
            return
        }

        var lines: [String] = []
        let df = ISO8601DateFormatter()
        lines.append("[HealthData] timestamp=\(df.string(from: sample.timestamp))")
        lines.append("  • age=\(Int(Date().timeIntervalSince(sample.timestamp)))s")
        lines.append("  • heartRateBPM=\(format(sample.heartRateBPM))")
        lines.append("  • hrvMS=\(format(sample.hrvMS))")
        lines.append("  • restingHeartRateBPM=\(format(sample.restingHeartRateBPM))")

        if let baselineProvider, let scorer {
            let baseline = baselineProvider()
            if baseline.isReady {
                let risk = scorer.score(sample: sample, baseline: baseline, includeDetails: true)
                lines.append("  • riskScore=\(risk.score0to100) level=\(risk.level.rawValue)")
                if let details = risk.details { lines.append("    details: \(details)") }
            } else {
                lines.append("  • riskScore=baseline not ready (need >= 50 samples)")
            }
        }

        print(lines.joined(separator: "\n"))
    }

    private func format(_ x: Double) -> String {
        String(format: "%.2f", x)
    }
}

// MARK: - Real-data friendly latest-sample hook
final class LatestSampleStore {
    static let shared = LatestSampleStore()
    private let queue = DispatchQueue(label: "LatestSampleStore.queue", qos: .utility)
    private var _latest: VitalSample?
    private init() {}

    var latest: VitalSample? {
        queue.sync { _latest }
    }

    func update(_ sample: VitalSample) {
        queue.async { self._latest = sample }
    }
}

extension HealthDataLogger {
    /// Start logging using the globally-updated latest sample store.
    /// Call `HealthDataLogger.shared.updateLatest(sample:)` whenever new data arrives.
    func startUsingLatestSample(baselineProvider: (() -> HydrationBaseline)? = nil,
                                scorer: HydrationRiskScorer? = nil) {
        start(sampleProvider: {
            // Fall back to a zeroed sample if none yet, so we still get periodic output
            if let s = LatestSampleStore.shared.latest { return s }
            return VitalSample(timestamp: Date(), heartRateBPM: 0, hrvMS: 0, restingHeartRateBPM: 0)
        }, baselineProvider: baselineProvider, scorer: scorer)
    }

    /// Convenience to push the newest sample from your HealthKit pipeline (or any source).
    func updateLatest(sample: VitalSample) {
        LatestSampleStore.shared.update(sample)
    }
}

