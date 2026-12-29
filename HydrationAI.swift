import Foundation

// MARK: - Daily observations and personal baselines
struct RunningStats: Codable {
    private(set) var n: Int = 0
    private(set) var mean: Double = 0
    private(set) var m2: Double = 0

    mutating func add(_ x: Double) {
        n += 1
        let delta = x - mean
        mean += delta / Double(n)
        m2 += delta * (x - mean)
    }

    var variance: Double { n > 1 ? m2 / Double(n - 1) : 0 }
    var std: Double { sqrt(max(0, variance)) }
}

private struct DailyVitals: Codable, Equatable {
    let day: Date
    let hr: Double
    let hrv: Double
    let rhr: Double
}

private struct PendingDailyVitals: Codable {
    let day: Date
    var hrSum: Double = 0
    var hrvSum: Double = 0
    var rhrSum: Double = 0
    var count: Int = 0

    mutating func add(_ sample: VitalSample) {
        hrSum += sample.heartRateBPM
        hrvSum += sample.hrvMS
        rhrSum += sample.restingHeartRateBPM
        count += 1
    }

    var record: DailyVitals? {
        guard count > 0 else { return nil }
        return DailyVitals(day: day, hr: hrSum / Double(count), hrv: hrvSum / Double(count), rhr: rhrSum / Double(count))
    }
}

private struct MetricBaseline {
    let mean: Double
    let std: Double
}

private struct LegacyMetricBaseline: Codable {
    let mean: Double
    let std: Double
}

struct VitalSample {
    let timestamp: Date
    let heartRateBPM: Double
    let hrvMS: Double
    let restingHeartRateBPM: Double
}

enum HydrationRiskLevel: String, Codable {
    case low = "Low"
    case moderate = "Moderate"
    case high = "High"
}

struct HydrationRisk {
    let score0to100: Int
    let level: HydrationRiskLevel
    let details: String?
}

struct HydrationBaseline: Codable {
    // Keep these legacy counters so existing UI and saved baseline files remain readable.
    var hr = RunningStats()
    var hrv = RunningStats()
    var rhr = RunningStats()

    private var longTermDays: [DailyVitals] = []
    private var shortTermDays: [DailyVitals] = []
    private var pendingDay: PendingDailyVitals?
    private(set) var consecutiveHighReadings = 0
    private var recoveryStartedOn: Date?
    private var illnessOrStressReported = false
    private var legacyLongTermHR: LegacyMetricBaseline?
    private var legacyLongTermHRV: LegacyMetricBaseline?
    private var legacyLongTermRHR: LegacyMetricBaseline?

    private enum CodingKeys: String, CodingKey {
        case hr, hrv, rhr, longTermDays, shortTermDays, pendingDay
        case consecutiveHighReadings, recoveryStartedOn, illnessOrStressReported
        case legacyLongTermHR, legacyLongTermHRV, legacyLongTermRHR
    }

    init() {}

    // Older app versions only saved the three running statistics. Decode them
    // without discarding user data; they remain available to the existing UI.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hr = try values.decodeIfPresent(RunningStats.self, forKey: .hr) ?? RunningStats()
        hrv = try values.decodeIfPresent(RunningStats.self, forKey: .hrv) ?? RunningStats()
        rhr = try values.decodeIfPresent(RunningStats.self, forKey: .rhr) ?? RunningStats()
        longTermDays = try values.decodeIfPresent([DailyVitals].self, forKey: .longTermDays) ?? []
        if longTermDays.isEmpty {
            if hr.n >= 2 { legacyLongTermHR = LegacyMetricBaseline(mean: hr.mean, std: hr.std) }
            if hrv.n >= 2 { legacyLongTermHRV = LegacyMetricBaseline(mean: hrv.mean, std: hrv.std) }
            if rhr.n >= 2 { legacyLongTermRHR = LegacyMetricBaseline(mean: rhr.mean, std: rhr.std) }
        } else {
            legacyLongTermHR = try values.decodeIfPresent(LegacyMetricBaseline.self, forKey: .legacyLongTermHR)
            legacyLongTermHRV = try values.decodeIfPresent(LegacyMetricBaseline.self, forKey: .legacyLongTermHRV)
            legacyLongTermRHR = try values.decodeIfPresent(LegacyMetricBaseline.self, forKey: .legacyLongTermRHR)
        }
        shortTermDays = try values.decodeIfPresent([DailyVitals].self, forKey: .shortTermDays) ?? []
        pendingDay = try values.decodeIfPresent(PendingDailyVitals.self, forKey: .pendingDay)
        consecutiveHighReadings = try values.decodeIfPresent(Int.self, forKey: .consecutiveHighReadings) ?? 0
        recoveryStartedOn = try values.decodeIfPresent(Date.self, forKey: .recoveryStartedOn)
        illnessOrStressReported = try values.decodeIfPresent(Bool.self, forKey: .illnessOrStressReported) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(hr, forKey: .hr)
        try values.encode(hrv, forKey: .hrv)
        try values.encode(rhr, forKey: .rhr)
        try values.encode(longTermDays, forKey: .longTermDays)
        try values.encode(shortTermDays, forKey: .shortTermDays)
        try values.encodeIfPresent(pendingDay, forKey: .pendingDay)
        try values.encode(consecutiveHighReadings, forKey: .consecutiveHighReadings)
        try values.encodeIfPresent(recoveryStartedOn, forKey: .recoveryStartedOn)
        try values.encode(illnessOrStressReported, forKey: .illnessOrStressReported)
        try values.encodeIfPresent(legacyLongTermHR, forKey: .legacyLongTermHR)
        try values.encodeIfPresent(legacyLongTermHRV, forKey: .legacyLongTermHRV)
        try values.encodeIfPresent(legacyLongTermRHR, forKey: .legacyLongTermRHR)
    }

    private static func startOfDay(_ date: Date) -> Date {
        Calendar.current.startOfDay(for: date)
    }

    private static func isValid(_ sample: VitalSample) -> Bool {
        (30...220).contains(sample.heartRateBPM)
            && (1...500).contains(sample.hrvMS)
            && (30...120).contains(sample.restingHeartRateBPM)
    }

    private func isShortBaselineFrozen(on date: Date) -> Bool {
        if illnessOrStressReported || consecutiveHighReadings >= 2 { return true }
        guard let recoveryStartedOn else { return false }
        let days = Calendar.current.dateComponents([.day], from: recoveryStartedOn, to: Self.startOfDay(date)).day ?? 0
        return days < 2
    }

    private mutating func saveCompletedDay(_ day: DailyVitals) {
        longTermDays.removeAll { Calendar.current.isDate($0.day, inSameDayAs: day.day) }
        longTermDays.append(day)
        longTermDays.sort { $0.day < $1.day }
        if !isShortBaselineFrozen(on: day.day) {
            shortTermDays.removeAll { Calendar.current.isDate($0.day, inSameDayAs: day.day) }
            shortTermDays.append(day)
            shortTermDays.sort { $0.day < $1.day }
        }
        let retentionStart = Calendar.current.date(byAdding: .day, value: -180, to: day.day) ?? day.day
        longTermDays.removeAll { $0.day < retentionStart }
        shortTermDays.removeAll { $0.day < retentionStart }
    }

    /// Add one valid reading. Samples are averaged by calendar day before they
    /// enter either baseline, so repeated polling cannot overweight a day.
    mutating func add(sample: VitalSample) {
        guard Self.isValid(sample) else { return }
        hr.add(sample.heartRateBPM)
        hrv.add(sample.hrvMS)
        rhr.add(sample.restingHeartRateBPM)
        let day = Self.startOfDay(sample.timestamp)
        if let pendingDay, !Calendar.current.isDate(pendingDay.day, inSameDayAs: day) {
            if let completed = pendingDay.record { saveCompletedDay(completed) }
            self.pendingDay = PendingDailyVitals(day: day)
        } else if pendingDay == nil {
            pendingDay = PendingDailyVitals(day: day)
        }
        self.pendingDay?.add(sample)
    }

    /// Seed baselines from HealthKit daily averages, including historical days.
    mutating func addDailyObservation(day: Date, hr: Double, hrv: Double, rhr: Double) {
        guard (30...220).contains(hr), (1...500).contains(hrv), (30...120).contains(rhr) else { return }
        let record = DailyVitals(day: Self.startOfDay(day), hr: hr, hrv: hrv, rhr: rhr)
        saveCompletedDay(record)
        self.hr.add(hr)
        self.hrv.add(hrv)
        self.rhr.add(rhr)
    }

    var validShortTermDayCount: Int { shortTermDays.count }

    func validShortTermDayCount(asOf date: Date) -> Int {
        let end = Self.startOfDay(date)
        let start = Calendar.current.date(byAdding: .day, value: -14, to: end) ?? end
        return shortTermDays.filter { $0.day >= start && $0.day < end }.count
    }

    var isReady: Bool {
        longTermDays.count >= 10 || (legacyLongTermHR != nil && legacyLongTermHRV != nil && legacyLongTermRHR != nil)
    }

    var beta: Double { beta(on: Date()) }

    func beta(on date: Date) -> Double {
        if illnessOrStressReported || consecutiveHighReadings >= 2 { return 0.3 }
        guard let recoveryStartedOn else { return 0.8 }
        let days = Calendar.current.dateComponents([.day], from: recoveryStartedOn, to: Self.startOfDay(date)).day ?? 0
        if days <= 0 { return 0.3 }
        if days == 1 { return 0.55 }
        return 0.8
    }

    mutating func setIllnessOrStressReported(_ reported: Bool, on date: Date) {
        guard reported != illnessOrStressReported else { return }
        illnessOrStressReported = reported
        if reported {
            recoveryStartedOn = nil
        } else {
            recoveryStartedOn = Self.startOfDay(date)
        }
    }

    mutating func resetRiskAdaptation() {
        consecutiveHighReadings = 0
        recoveryStartedOn = nil
        illnessOrStressReported = false
    }

    mutating func recordMathScore(_ score: Int, on date: Date) {
        if score >= 70 {
            consecutiveHighReadings += 1
            if consecutiveHighReadings >= 2 { recoveryStartedOn = nil }
        } else {
            if consecutiveHighReadings >= 2 { recoveryStartedOn = Self.startOfDay(date) }
            consecutiveHighReadings = 0
        }
    }

    private func shortStats(_ keyPath: KeyPath<DailyVitals, Double>, on date: Date) -> MetricBaseline? {
        let end = Self.startOfDay(date)
        let start = Calendar.current.date(byAdding: .day, value: -14, to: end) ?? end
        let values = shortTermDays.filter { $0.day >= start && $0.day < end }.map { $0[keyPath: keyPath] }
        guard values.count >= 10 else { return nil }
        return Self.welford(values)
    }

    private func longStats(_ keyPath: KeyPath<DailyVitals, Double>, legacy: LegacyMetricBaseline?, on date: Date) -> MetricBaseline? {
        let end = Self.startOfDay(date)
        let start = Calendar.current.date(byAdding: .day, value: -90, to: end) ?? end
        let values = longTermDays.filter { $0.day >= start && $0.day < end }.map { $0[keyPath: keyPath] }
        guard values.count >= 2 else {
            if let legacy, legacy.std > 1e-9 { return MetricBaseline(mean: legacy.mean, std: legacy.std) }
            return nil
        }

        // Establish an initial variability estimate, then update daily with
        // alpha=2/(90+1). Clip outliers to 3 SD so brief abnormalities cannot
        // drag the long-term anchor quickly.
        let seedCount = min(10, values.count)
        var state = Self.welford(Array(values.prefix(seedCount)))
        guard seedCount < values.count else { return state }
        let alpha = 2.0 / 91.0
        for value in values.dropFirst(seedCount) {
            let previousMean = state.mean
            let limit = max(3.0 * state.std, 1e-6)
            let clipped = min(max(value, previousMean - limit), previousMean + limit)
            let delta = clipped - previousMean
            let mean = previousMean + alpha * delta
            let variance = max(0, (1 - alpha) * (state.std * state.std + alpha * delta * delta))
            state = MetricBaseline(mean: mean, std: sqrt(variance))
        }
        return state
    }

    private static func welford(_ values: [Double]) -> MetricBaseline {
        guard !values.isEmpty else { return MetricBaseline(mean: 0, std: 0) }
        var stats = RunningStats()
        values.forEach { stats.add($0) }
        return MetricBaseline(mean: stats.mean, std: stats.std)
    }

    func mean(for metric: String, on date: Date = Date()) -> Double? {
        let keyPath: KeyPath<DailyVitals, Double>
        switch metric { case "hr": keyPath = \.hr; case "hrv": keyPath = \.hrv; default: keyPath = \.rhr }
        return shortStats(keyPath, on: date)?.mean ?? longStats(keyPath, legacy: legacyMean(for: metric), on: date)?.mean
    }

    private func legacyMean(for metric: String) -> LegacyMetricBaseline? {
        switch metric { case "hr": return legacyLongTermHR; case "hrv": return legacyLongTermHRV; default: return legacyLongTermRHR }
    }

    func zScore(_ value: Double, metric: String, on date: Date, betaOverride: Double? = nil) -> Double? {
        let keyPath: KeyPath<DailyVitals, Double>
        switch metric { case "hr": keyPath = \.hr; case "hrv": keyPath = \.hrv; default: keyPath = \.rhr }
        guard let long = longStats(keyPath, legacy: legacyMean(for: metric), on: date), long.std > 1e-9 else { return nil }
        let short = shortStats(keyPath, on: date)
        let beta = betaOverride ?? beta(on: date)
        let zLong = (value - long.mean) / long.std
        guard let short, short.std > 1e-9 else { return zLong }
        let zShort = (value - short.mean) / short.std
        return beta * zShort + (1 - beta) * zLong
    }
}

// MARK: - Risk scorer
final class HydrationRiskScorer {
    func score(sample: VitalSample, baseline: HydrationBaseline, activity: ActivityContext? = nil, includeDetails: Bool = false) -> HydrationRisk {
        func calculate(beta: Double) -> (Double, Double, Double, Int) {
            let zHR = baseline.zScore(sample.heartRateBPM, metric: "hr", on: sample.timestamp, betaOverride: beta) ?? 0
            let zHRV = baseline.zScore(sample.hrvMS, metric: "hrv", on: sample.timestamp, betaOverride: beta) ?? 0
            let zRHR = baseline.zScore(sample.restingHeartRateBPM, metric: "rhr", on: sample.timestamp, betaOverride: beta) ?? 0
            let hrBad = max(0, zHR)
            let hrvBad = max(0, -zHRV)
            let rhrBad = max(0, zRHR)
            let exertionLevel = activity?.exertionLevel ?? 0
            let hrAdj = hrBad * (1 - 0.60 * exertionLevel)
            let riskRaw = 0.28 * hrAdj + 0.38 * hrvBad + 0.34 * rhrBad
            let riskMath = min(max(riskRaw / 2.4, 0), 1)
            return (zHR, zHRV, zRHR, Int((100 * riskMath).rounded()))
        }

        var beta = baseline.beta(on: sample.timestamp)
        var (zHR, zHRV, zRHR, score) = calculate(beta: beta)
        // The current reading completes a two-reading high streak. Apply beta=.3
        // to this reading as soon as its standard-beta score confirms the streak.
        if baseline.consecutiveHighReadings == 1 && score >= 70 {
            beta = 0.3
            (zHR, zHRV, zRHR, score) = calculate(beta: beta)
        }
        let level: HydrationRiskLevel = score < 35 ? .low : (score < 70 ? .moderate : .high)
        let exertionLevel = activity?.exertionLevel ?? 0
        let hrAdj = max(0, zHR) * (1 - 0.60 * exertionLevel)
        let details = includeDetails
            ? "zHR=\(String(format: "%.2f", zHR)), zHRV=\(String(format: "%.2f", zHRV)), zRHR=\(String(format: "%.2f", zRHR)), hrAdj=\(String(format: "%.2f", hrAdj)), exertion=\(String(format: "%.2f", exertionLevel)), beta=\(String(format: "%.2f", beta))"
            : nil
        return HydrationRisk(score0to100: score, level: level, details: details)
    }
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

