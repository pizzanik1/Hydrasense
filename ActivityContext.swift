//
//  ActivityContext.swift
//  Real Hydrasense
//
//  Created by Nikhil K on 2/26/26.
//

import Foundation

struct ActivityContext {
    let windowMinutes: Int
    let steps: Double
    let activeEnergyKcal: Double

    /// Very simple classifier: “active recently” if either is above threshold.
    /// Tune if you want.
    var isActive: Bool {
        steps >= 20 || activeEnergyKcal >= 8
    }

    var summary: String {
        "steps\(Int(steps)) / kcal\(Int(activeEnergyKcal)) in \(windowMinutes)m"
    }
}
