func openPlot(path: String, limit: UInt32) throws -> any PlotStream {
    UniFFIPlotStream(plot: try mapError { try ComparisonPlot.open(path: path, lineLimit: limit) })
}

private func mapError<T>(_ action: () throws -> T) throws -> T {
    do {
        return try action()
    } catch PlotError.InvalidInput {
        throw ProbeError.invalidInput
    } catch PlotError.SourceUnavailable {
        throw ProbeError.sourceUnavailable
    } catch PlotError.ResourceLimit {
        throw ProbeError.resourceLimit
    } catch {
        throw ProbeError.engineFailed
    }
}

private struct UniFFIPlotStream: PlotStream {
    let plot: ComparisonPlot

    func next(_ consume: (ProbeSegment) throws -> Void) throws -> Int {
        let segments = try mapError { try plot.nextBatch(capacity: 4096) }
        for segment in segments {
            try consume(ProbeSegment(
                x1: segment.x1, y1: segment.y1, x2: segment.x2, y2: segment.y2,
                strokeIndex: segment.strokeIndex, segmentOffset: segment.segmentOffset
            ))
        }
        return segments.count
    }
}
