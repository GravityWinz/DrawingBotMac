import DrawingBotBridge

func openPlot(path: String, limit: UInt32) throws -> any PlotStream {
    guard MemoryLayout<DBMSegment>.stride == 40 else { throw ProbeError.engineFailed }
    guard !path.utf8.contains(0) else { throw ProbeError.invalidInput }
    var handle: OpaquePointer?
    let status = path.withCString { dbm_plot_open($0, limit, &handle) }
    try check(status)
    guard let handle else { throw ProbeError.engineFailed }
    return CPlotStream(handle: handle)
}

private func check(_ status: Int32) throws {
    switch Int(status) {
    case DBM_SUCCESS: return
    case DBM_INVALID_INPUT: throw ProbeError.invalidInput
    case DBM_SOURCE_UNAVAILABLE: throw ProbeError.sourceUnavailable
    case DBM_RESOURCE_LIMIT: throw ProbeError.resourceLimit
    default: throw ProbeError.engineFailed
    }
}

private final class CPlotStream: PlotStream {
    private let handle: OpaquePointer
    private var scratch = Array(repeating: DBMSegment(), count: 4096)

    init(handle: OpaquePointer) {
        self.handle = handle
    }

    deinit {
        dbm_plot_close(handle)
    }

    func next(_ consume: (ProbeSegment) throws -> Void) throws -> Int {
        var count = 0
        try scratch.withUnsafeMutableBufferPointer { buffer in
            try check(dbm_plot_next(handle, buffer.baseAddress, buffer.count, &count))
        }
        for segment in scratch.prefix(count) {
            try consume(ProbeSegment(
                x1: segment.x1, y1: segment.y1, x2: segment.x2, y2: segment.y2,
                strokeIndex: segment.stroke_index, segmentOffset: segment.segment_offset
            ))
        }
        return count
    }
}
