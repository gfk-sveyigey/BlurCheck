import Foundation

struct CalibrationModel: Codable, Sendable {
    let schemaVersion: Int
    let datasetID: String
    let domain: String
    let engineSignature: String
    let createdAt: Date
    let targetDefinition: String
    let binCount: Int
    let minimumSamples: Int
    let binsByKind: [EffectKind: [CalibrationBin]]
    let validation: [CalibrationValidation]

    /// Requires an explicitly attested domain. Imported user images default to nil.
    func estimate(kind: EffectKind, matchScore: Double, engineSignature: String, verifiedDomain: String?) -> CalibrationEstimate? {
        guard schemaVersion == 1, self.engineSignature == engineSignature, verifiedDomain == domain,
              matchScore.isFinite, (0...1).contains(matchScore), binCount > 0, minimumSamples > 0,
              let validation = validation.first(where: { $0.kind == kind && $0.accepted }),
              let bin = bin(kind: kind, score: matchScore), bin.count >= minimumSamples,
              bin.correct >= 0, bin.correct <= bin.count else { return nil }
        let interval = ConfidenceCalibrator.wilson(correct: bin.correct, count: bin.count)
        return CalibrationEstimate(empiricalAccuracy: bin.accuracy, lower95: interval.lowerBound, upper95: interval.upperBound,
            independentImageCount: bin.count, heldOutImageCount: validation.count,
            heldOutBrierScore: validation.brierScore, heldOutCalibrationError: validation.expectedCalibrationError,
            datasetID: datasetID, domain: domain)
    }

    fileprivate func bin(kind: EffectKind, score: Double) -> CalibrationBin? {
        let cell = min(binCount - 1, Int(score * Double(binCount)))
        return binsByKind[kind]?.first {
            $0.cells.contains(cell) && score >= $0.minimumScore && score <= $0.maximumScore && $0.count >= minimumSamples
        }
    }
}

enum ConfidenceCalibrator {
    /// Fits monotone bin accuracy using PAV; evaluates it on disjoint source images.
    /// One independent source image contributes at most one record across the dataset.
    static func fit(training: [CalibrationRecord], validation: [CalibrationRecord], datasetID: String,
                    domain: String, engineSignature: String,
                    configuration: CalibrationConfiguration = CalibrationConfiguration()) throws -> CalibrationModel {
        guard !datasetID.isEmpty, !domain.isEmpty, !engineSignature.isEmpty else { throw CalibrationError.missingMetadata }
        guard (1...100).contains(configuration.binCount), configuration.minimumSamplesPerBin > 0,
              configuration.minimumValidationPerKind > 0,
              (0...1).contains(configuration.minimumValidationCoverage),
              (0...1).contains(configuration.maximumExpectedCalibrationError) else { throw CalibrationError.invalidConfiguration }
        let all = training + validation
        guard all.allSatisfy({ !$0.sourceImageID.isEmpty && $0.matchScore.isFinite && (0...1).contains($0.matchScore) }) else {
            throw CalibrationError.invalidRecords
        }
        guard Set(all.map(\.sourceImageID)).count == all.count else { throw CalibrationError.duplicateOrLeakedSourceImages }
        var byKind = [EffectKind: [CalibrationBin]]()
        for kind in EffectKind.allCases {
            let rows = training.filter { $0.predictedKind == kind }
            var bins = [CalibrationBin]()
            for cell in 0..<configuration.binCount {
                let records = rows.filter { min(configuration.binCount - 1, Int($0.matchScore * Double(configuration.binCount))) == cell }
                guard !records.isEmpty else { continue }
                bins.append(CalibrationBin(cells: [cell], count: records.count, correct: records.filter(\.correct).count,
                    minimumScore: records.map(\.matchScore).min()!, maximumScore: records.map(\.matchScore).max()!))
                // Pool adjacent violators so higher fit bins never imply lower accuracy.
                while bins.count >= 2 && bins[bins.count - 2].accuracy > bins[bins.count - 1].accuracy {
                    let right = bins.removeLast(), left = bins.removeLast()
                    bins.append(CalibrationBin(cells: left.cells + right.cells, count: left.count + right.count,
                        correct: left.correct + right.correct, minimumScore: min(left.minimumScore, right.minimumScore),
                        maximumScore: max(left.maximumScore, right.maximumScore)))
                }
            }
            byKind[kind] = bins
        }
        let preliminary = CalibrationModel(schemaVersion: 1, datasetID: datasetID, domain: domain, engineSignature: engineSignature, createdAt: Date(),
            targetDefinition: "effect kind + radius <= max(0.5px,15%); alpha <=0.04; each RGB channel <=0.04; pixelation block and grid exact; gradient angle<=5deg, stops/center<=0.05, radius<=max(0.05,10%), opacity/RGB<=0.04",
            binCount: configuration.binCount, minimumSamples: configuration.minimumSamplesPerBin,
            binsByKind: byKind, validation: [])
        var reports = [CalibrationValidation]()
        for kind in EffectKind.allCases {
            let rows = validation.filter { $0.predictedKind == kind }
            var squares = 0.0, count = 0
            var groups = [Int: (predicted: Double, correct: Double, count: Int)]()
            for row in rows {
                guard let bin = preliminary.bin(kind: kind, score: row.matchScore) else { continue }
                let probability = bin.accuracy, label = row.correct ? 1.0 : 0.0
                squares += (probability - label) * (probability - label); count += 1
                let cell = min(configuration.binCount - 1, Int(row.matchScore * Double(configuration.binCount)))
                var group = groups[cell] ?? (0, 0, 0)
                group.predicted += probability; group.correct += label; group.count += 1
                groups[cell] = group
            }
            let coverage = rows.isEmpty ? 0 : Double(count) / Double(rows.count)
            let ece = count == 0 ? 1 : groups.values.reduce(0.0) { sum, group in
                sum + abs(group.predicted - group.correct) / Double(count)
            }
            let brier = count == 0 ? 1 : squares / Double(count)
            let accepted = count >= configuration.minimumValidationPerKind && coverage >= configuration.minimumValidationCoverage &&
                ece <= configuration.maximumExpectedCalibrationError
            reports.append(CalibrationValidation(kind: kind, count: count, coverage: coverage,
                brierScore: brier, expectedCalibrationError: ece, accepted: accepted))
        }
        return CalibrationModel(schemaVersion: preliminary.schemaVersion, datasetID: datasetID, domain: domain,
            engineSignature: engineSignature, createdAt: preliminary.createdAt, targetDefinition: preliminary.targetDefinition,
            binCount: preliminary.binCount, minimumSamples: preliminary.minimumSamples, binsByKind: byKind, validation: reports)
    }

    /// 95% Wilson binomial interval, assuming independent image-level outcomes.
    static func wilson(correct: Int, count: Int) -> ClosedRange<Double> {
        guard count > 0, correct >= 0, correct <= count else { return 0...1 }
        let n = Double(count), p = Double(correct) / n, z = 1.95996398454
        let denominator = 1 + z * z / n
        let center = (p + z * z / (2 * n)) / denominator
        let half = z * sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / denominator
        return max(0, center - half)...min(1, center + half)
    }
}
