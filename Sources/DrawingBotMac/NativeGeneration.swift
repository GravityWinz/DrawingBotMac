import Foundation
#if DRAWINGBOT_ENGINE
import DrawingBotBridge
import os
#endif

enum NativeGeneration {
    #if DRAWINGBOT_ENGINE
    static let available = true
    #else
    static let available = false
    #endif

    static func run(
        _ request: GenerationRequest,
        publish: @escaping @Sendable (GenerationUpdate) -> Void
    ) throws -> GeneratedDrawing {
        try run(request, publish: publish, observeCheckpoint: nil)
    }

    static func run(
        _ request: GenerationRequest,
        publish: @escaping @Sendable (GenerationUpdate) -> Void,
        observeCheckpoint: (@Sendable (UInt32) -> Void)?
    ) throws -> GeneratedDrawing {
        #if DRAWINGBOT_ENGINE
        let interval = signposter.beginInterval("Generation", id: signposter.makeSignpostID())
        defer { signposter.endInterval("Generation", interval) }
        try Task.checkCancellation()
        let configuration = request.configuration
        let provenance = try provenance()
        var settings = DBMSettings(
            width_mm: configuration.paper.widthMm, height_mm: configuration.paper.heightMm,
            margin_mm: configuration.paper.marginMm, pen_width_mm: configuration.pen.widthMm,
            seed: configuration.seed, line_limit: UInt32(configuration.lineMaxLimit),
            min_length: UInt32(configuration.minLineLength), max_length: UInt32(configuration.maxLineLength)
        )
        let progress = EngineProgress(total: configuration.lineMaxLimit, publish: publish, observeCheckpoint: observeCheckpoint)
        var handle: OpaquePointer?
        var info = DBMPlotInfo()
        let status = try withStagedSource(request) { file in
            let engine = signposter.beginInterval("Engine computation", id: signposter.makeSignpostID())
            defer { signposter.endInterval("Engine computation", engine) }
            return withExtendedLifetime(progress) {
                file.withUnsafeFileSystemRepresentation { path in
                    dbm_run_open(path, &settings, { context, stage, count in
                        guard let context, !Task.isCancelled else { return 1 }
                        Unmanaged<EngineProgress>.fromOpaque(context).takeUnretainedValue().report(stage, Int(count))
                        return 0
                    }, Unmanaged.passUnretained(progress).toOpaque(), &handle, &info)
                }
            }
        }
        try check(status)
        guard let handle else { throw GenerationError.engine }
        let paper = PreviewFixture.Paper(width: configuration.paper.widthMm, height: configuration.paper.heightMm, units: "mm")
        let pen = PreviewFixture.Pen(id: configuration.pen.id, color: configuration.pen.color, widthMm: configuration.pen.widthMm)
        let total = Int(info.segment_count)
        let raster: PreviewFixture.WorkingImage
        let assembly: GeometryAssembly

        func fixture(_ strokes: [PreviewFixture.Stroke], count: Int, raster: PreviewFixture.WorkingImage) -> PreviewFixture {
            PreviewFixture(paper: paper, pen: pen, workingImage: raster, source: request.source.name,
                           strokes: strokes, segmentCount: count)
        }

        do {
            defer { dbm_plot_close(handle) }
            try Task.checkCancellation()
            raster = try workingImage(info, source: request.source)
            guard total <= configuration.lineMaxLimit, info.stroke_count <= info.segment_count else {
                throw GenerationError.resourceLimit
            }
            let transfer = signposter.beginInterval("Geometry transfer", id: signposter.makeSignpostID())
            defer { signposter.endInterval("Geometry transfer", transfer) }
            assembly = try readGeometry(handle, total: total, strokes: Int(info.stroke_count), paper: paper) { first in
                // Keep one provisional layer, drawn from whole strokes in the first batch.
                if let partial = try? StrokePreview(fixture: fixture(first, count: first.reduce(0) { $0 + $1.segments.count }, raster: raster)) {
                    publish(.preview(partial))
                }
            } advance: { received in
                progress.update(.transfer, completed: received, total: total)
            }
        }
        try Task.checkCancellation()
        progress.update(.preview, completed: nil, total: total)
        let preview = try StrokePreview(fixture: fixture(assembly.strokes, count: total, raster: raster))
        try Task.checkCancellation()
        return GeneratedDrawing(request: request, provenance: provenance, preview: preview)
        #else
        throw GenerationError.unavailable
        #endif
    }
}

#if DRAWINGBOT_ENGINE
private let signposter = OSSignposter(subsystem: "DrawingBotMac", category: "Jobs")

private final class EngineProgress {
    let total: Int
    let publish: @Sendable (GenerationUpdate) -> Void
    private let observeCheckpoint: (@Sendable (UInt32) -> Void)?
    private var last: GenerationProgress.Stage?
    private var lastPublished = ContinuousClock.now

    init(total: Int, publish: @escaping @Sendable (GenerationUpdate) -> Void,
         observeCheckpoint: (@Sendable (UInt32) -> Void)?) {
        self.total = total
        self.publish = publish
        self.observeCheckpoint = observeCheckpoint
    }

    func report(_ stage: UInt32, _ count: Int) {
        observeCheckpoint?(stage)
        switch stage {
        case UInt32(DBM_PREPARATION): update(.preparation, completed: nil, total: total)
        case UInt32(DBM_SEED_SEARCH), UInt32(DBM_GENERATION): update(.generation, completed: count, total: total)
        case UInt32(DBM_FINALIZATION): update(.finalization, completed: nil, total: total)
        default: break
        }
    }

    func update(_ stage: GenerationProgress.Stage, completed: Int?, total: Int) {
        let now = ContinuousClock.now
        guard stage != last || lastPublished.duration(to: now) >= .milliseconds(100) else { return }
        last = stage
        lastPublished = now
        let fraction = completed.flatMap { total > 0 ? min(1, Double($0) / Double(total)) : nil }
        publish(.progress(.init(stage: stage, fraction: fraction)))
    }
}

private extension NativeGeneration {
    static func withStagedSource<T>(_ request: GenerationRequest, use: (URL) -> T) throws -> T {
        let staging = FileManager.default.temporaryDirectory.appending(path: request.id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: staging) }
        let image = try request.source.engineImage()
        try Task.checkCancellation()
        let file = staging.appending(path: "source.\(image.fileExtension)")
        try image.bytes.write(to: file, options: .withoutOverwriting)
        try Task.checkCancellation()
        return use(file)
    }

    static func provenance() throws -> EngineProvenance {
        let bytes = dbm_engine_provenance()
        guard let pointer = bytes.bytes, (1...1024).contains(bytes.count) else { throw GenerationError.engine }
        return try JSONDecoder().decode(EngineProvenance.self, from: Data(bytes: pointer, count: bytes.count))
    }

    static func workingImage(_ info: DBMPlotInfo, source: DrawingSource) throws -> PreviewFixture.WorkingImage {
        guard (1...3072).contains(info.width), (1...3072).contains(info.height),
              info.source_width == source.orientedWidth, info.source_height == source.orientedHeight,
              info.clip_left < info.width, info.clip_top < info.height,
              (1...(info.width - info.clip_left)).contains(info.clip_width),
              (1...(info.height - info.clip_top)).contains(info.clip_height)
        else { throw GenerationError.invalidGeometry }
        return .init(widthPx: Int(info.width), heightPx: Int(info.height),
                     sourceWidthPx: Int(info.source_width), sourceHeightPx: Int(info.source_height),
                     clipLeftPx: Int(info.clip_left), clipTopPx: Int(info.clip_top),
                     plottableWidthPx: Int(info.clip_width), plottableHeightPx: Int(info.clip_height))
    }

    static func check(_ status: Int32) throws {
        switch status {
        case Int32(DBM_SUCCESS): break
        case Int32(DBM_CANCELLED): throw CancellationError()
        case Int32(DBM_INVALID_INPUT): throw GenerationError.invalidInput
        case Int32(DBM_SOURCE_UNAVAILABLE): throw GenerationError.unreadable
        case Int32(DBM_RESOURCE_LIMIT): throw GenerationError.resourceLimit
        default: throw GenerationError.engine
        }
    }

    static func readGeometry(
        _ handle: OpaquePointer, total: Int, strokes: Int, paper: PreviewFixture.Paper,
        preview: ([PreviewFixture.Stroke]) -> Void, advance: (Int) -> Void
    ) throws -> GeometryAssembly {
        let capacity = 4096
        let buffer = UnsafeMutablePointer<DBMSegment>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        var assembly = GeometryAssembly(paper: paper, expectedSegments: total, expectedStrokes: strokes)
        var firstBatch = true
        while true {
            try Task.checkCancellation()
            var count = 0
            try check(dbm_plot_next(handle, buffer, capacity, &count))
            guard count >= 0, count <= capacity else { throw GenerationError.invalidGeometry }
            if count == 0 { break }
            for segment in UnsafeBufferPointer(start: buffer, count: count) {
                try assembly.append(segment) { index in
                    var id = DBMBytes()
                    var group = DBMBytes()
                    try check(dbm_plot_ids(handle, index, &id, &group))
                    let sourceID = try identifier(id)
                    return (sourceID, group.count == 0 ? sourceID : try identifier(group))
                }
            }
            advance(assembly.received)
            if firstBatch, !assembly.strokes.isEmpty {
                preview(assembly.strokes)
            }
            firstBatch = false
        }
        try assembly.complete()
        return assembly
    }

    static func identifier(_ bytes: DBMBytes) throws -> String {
        guard let pointer = bytes.bytes, (1...128).contains(bytes.count),
              let id = String(bytes: UnsafeBufferPointer(start: pointer, count: bytes.count), encoding: .utf8)
        else { throw GenerationError.invalidGeometry }
        return id
    }
}

private struct GeometryAssembly {
    let paper: PreviewFixture.Paper
    let expectedSegments: Int
    let expectedStrokes: Int
    private(set) var strokes: [PreviewFixture.Stroke] = []
    private(set) var received = 0
    private var open: (id: String, group: String, segments: [PreviewFixture.Segment])?
    private var identifiers: Set<String> = []

    init(paper: PreviewFixture.Paper, expectedSegments: Int, expectedStrokes: Int) {
        self.paper = paper
        self.expectedSegments = expectedSegments
        self.expectedStrokes = expectedStrokes
    }

    mutating func append(_ record: DBMSegment, ids: (UInt32) throws -> (String, String)) throws {
        guard received < expectedSegments,
              (0...paper.width).contains(record.x1), (0...paper.width).contains(record.x2),
              (0...paper.height).contains(record.y1), (0...paper.height).contains(record.y2)
        else { throw GenerationError.invalidGeometry }

        if record.segment_offset == 0 {
            finishStroke()
            guard strokes.count < expectedStrokes, record.stroke_index == strokes.count else {
                throw GenerationError.invalidGeometry
            }
            let (id, group) = try ids(record.stroke_index)
            guard identifiers.insert(id).inserted else { throw GenerationError.invalidGeometry }
            open = (id, group, [])
        }
        guard let offset = open?.segments.count, record.stroke_index == strokes.count, record.segment_offset == offset else {
            throw GenerationError.invalidGeometry
        }
        open?.segments.append(.init(x1: record.x1, y1: record.y1, x2: record.x2, y2: record.y2))
        received += 1
    }

    mutating func complete() throws {
        finishStroke()
        guard received == expectedSegments, strokes.count == expectedStrokes else { throw GenerationError.invalidGeometry }
    }

    private mutating func finishStroke() {
        if let open {
            strokes.append(.init(id: open.id, groupId: open.group, segments: open.segments))
            self.open = nil
        }
    }
}
#endif
