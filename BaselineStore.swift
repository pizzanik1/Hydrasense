//
//  BaselineStore.swift
//  Real Hydrasense
//
//  Created by Nikhil K on 2/20/26.
//

import Foundation

final class BaselineStore {
    static let shared = BaselineStore()
    private init() {}

    private let baselineKey = "hydrasense.baseline.json"
    private let startDateKey = "hydrasense.baselineStart"

    private var baselineURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent(baselineKey)
    }

    func saveBaseline(_ baseline: HydrationBaseline) {
        do {
            let data = try JSONEncoder().encode(baseline)
            try data.write(to: baselineURL, options: [.atomic])
        } catch {
            // optional: print(error)
        }
    }

    func loadBaseline() -> HydrationBaseline {
        do {
            let data = try Data(contentsOf: baselineURL)
            return try JSONDecoder().decode(HydrationBaseline.self, from: data)
        } catch {
            return HydrationBaseline()
        }
    }

    func saveStartDateIfNeeded() -> Date {
        if let existing = UserDefaults.standard.object(forKey: startDateKey) as? Date {
            return existing
        }
        let now = Date()
        UserDefaults.standard.set(now, forKey: startDateKey)
        return now
    }

    func loadStartDate() -> Date? {
        UserDefaults.standard.object(forKey: startDateKey) as? Date
    }

    func reset() {
        try? FileManager.default.removeItem(at: baselineURL)
        UserDefaults.standard.removeObject(forKey: startDateKey)
    }
}
