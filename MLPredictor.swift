//
//  MLpredictor.swift
//  Real Hydrasense
//
//  Created by Nikhil K on 2/19/26.
//

import Foundation
import CoreML

final class MLPredictor {
    static let shared = MLPredictor()
    private init() {}
 
    private lazy var model: Hydrasense_AI? = {
        try? Hydrasense_AI(configuration: MLModelConfiguration())
    }()

    /// Probability that the reading is "off"
    func offProbability(sample: VitalSample) -> Double? {
        guard let model = model else { return nil }

        do {
            let input = Hydrasense_AIInput(
                heartRateBPM: sample.heartRateBPM,
                hrvMS: sample.hrvMS,
                restingHeartRateBPM: sample.restingHeartRateBPM
            )

            let out = try model.prediction(input: input)
            return out.labelProbability["off"]
        } catch {
            return nil
        }
    }
}
