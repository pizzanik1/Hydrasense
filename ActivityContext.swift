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

    /// Relative recent exertion (0...1), normalized for the measurement window.
    /// Steps and active energy are contextual signals, not direct hydration measurements.
    var exertionLevel: Double {
        let minutes = max(Double(windowMinutes), 1)
        let stepRate = max(steps, 0) / minutes / 20.0
        let energyRate = max(activeEnergyKcal, 0) / minutes / 2.0
        return min(max(max(stepRate, energyRate), 0), 1)
    }

    var summary: String {
        "steps\(Int(steps)) / kcal\(Int(activeEnergyKcal)) in \(windowMinutes)m"
    }
}
