import Foundation

final class DataLogger {
    static let shared = DataLogger()
    private init() {}

    private let fileName = "hydrasense_training.csv"

    private var fileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent(fileName)
    }

    func ensureHeader() {
        if FileManager.default.fileExists(atPath: fileURL.path) { return }
        let header = "timestamp,heartRateBPM,hrvMS,restingHeartRateBPM,label\n"
        try? header.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    func append(sample: VitalSample, label: String) {
        ensureHeader()
        let row = "\(iso(sample.timestamp)),\(sample.heartRateBPM),\(sample.hrvMS),\(sample.restingHeartRateBPM),\(label)\n"
        guard let data = row.data(using: .utf8) else { return }

        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                let handle = try FileHandle(forWritingTo: fileURL)
                defer {
                    do { try handle.close() } catch { /* optionally log close error */ }
                }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } catch {
                // Optionally handle/log error
                // print("DataLogger append error: \(error)")
            }
        } else {
            do {
                try data.write(to: fileURL)
            } catch {
                // Optionally handle/log error
                // print("DataLogger initial write error: \(error)")
            }
        }
    }

    func exportPath() -> String {
        fileURL.path
    }

    private func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        return f.string(from: date)
    }
}
