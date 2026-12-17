import Foundation

/// Computes the one adjustment that makes a refused Slime edit valid: a longer emission
/// interval of the same layer. Pure: it works on copies of the candidate and never
/// touches a document, a preview or a budget. All limits stay with `WSSSceneDocumentV1.scene()`;
/// this only searches for the smallest interval that validation accepts.
enum WSSSlimeIntervalSolver {
    /// The proposal, or `nil` when none is needed or none is unambiguous.
    ///
    /// - Parameters:
    ///   - baseline: the valid model before the edit.
    ///   - candidate: the baseline with the requested change applied to the layer at `index`.
    static func proposal(
        baseline: WSSSceneDocumentV1, candidate: WSSSceneDocumentV1, layer index: Int
    ) -> WSSDependentProposal? {
        guard baseline.layers.indices.contains(index),
            candidate.layers.count == baseline.layers.count,
            case .slime(let before) = baseline.layers[index].content,
            case .slime(let wanted) = candidate.layers[index].content
        else { return nil }
        // Only this layer may differ; other layers are never adjusted.
        guard baseline.title == candidate.title, baseline.canvas == candidate.canvas,
            baseline.background == candidate.background,
            zip(baseline.layers.indices, zip(baseline.layers, candidate.layers)).allSatisfy({
                $0.0 == index || $0.1.0 == $0.1.1
            })
        else { return nil }
        // The interval is itself the requested value, or irrelevant for the timing.
        guard wanted.configuration.dropInterval == before.configuration.dropInterval,
            wanted.configuration.timing == .fixedInterval
        else { return nil }

        var floor = 0
        do {
            _ = try candidate.explainingLimits { try candidate.scene() }
            return nil
        } catch let error as WSSSlimeTimingError {
            switch error {
            case .minimum(let seconds), .formationsMinimum(let seconds), .flowMinimum(let seconds):
                guard seconds <= WSSSlimeConfiguration.intervalRange.upperBound else { return nil }
                floor = milliseconds(seconds)
            case .sceneCapacity, .flowSceneCapacity:
                break
            default:
                return nil
            }
        } catch {
            return nil
        }

        let upper = milliseconds(WSSSlimeConfiguration.intervalRange.upperBound)
        var low = max(floor, milliseconds(wanted.configuration.dropInterval) + 1)
        func model(_ ms: Int) -> WSSSceneDocumentV1 {
            var model = candidate
            var layer = wanted
            layer.configuration.dropInterval = seconds(ms)
            model.layers[index].content = .slime(layer)
            return model
        }
        func valid(_ ms: Int) -> Bool {
            let trial = model(ms)
            return (try? trial.explainingLimits { try trial.scene() }) != nil
        }
        guard low <= upper, valid(upper) else { return nil }
        // Validity grows with the interval (minimum and reserved falls), so the smallest
        // valid millisecond is found by bisection. The starting point is already a bound.
        var high = upper
        while low < high {
            let middle = low + (high - low) / 2
            if valid(middle) { high = middle } else { low = middle + 1 }
        }
        let result = model(low)
        guard (try? result.explainingLimits { try result.scene() }) != nil else { return nil }
        return WSSDependentProposal(
            adjustments: [
                .init(
                    layerIndex: index, parameter: .slimeEmissionInterval,
                    old: wanted.configuration.dropInterval, new: seconds(low))
            ], model: result)
    }

    /// The interval grid of the existing rounding rule: whole milliseconds.
    private static func milliseconds(_ seconds: Float) -> Int {
        Int((Double(seconds) * 1000).rounded())
    }
    private static func seconds(_ milliseconds: Int) -> Float { Float(Double(milliseconds) / 1000) }
}
