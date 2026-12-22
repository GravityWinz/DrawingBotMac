import Foundation
#if DRAWINGBOT_SVG
import DrawingBotSVG
#endif

enum SVGExport {
    enum ExportError: LocalizedError {
        case unavailable, invalidDrawing, resourceLimit, failed

        var errorDescription: String? {
            switch self {
            case .unavailable: "Run the engine-enabled app to export SVG."
            case .invalidDrawing: "The accepted drawing contains invalid SVG geometry."
            case .resourceLimit: "The drawing exceeds the SVG export limits."
            case .failed: "The SVG exporter could not complete."
            }
        }
    }

    struct AssignedStroke {
        let penIndex: Int
        let stroke: PreviewFixture.Stroke
    }

    #if DRAWINGBOT_SVG
    static let available = true
    #else
    static let available = false
    #endif

    static func data(for fixture: PreviewFixture) throws -> Data {
        let assignments = try fixture.strokes.map { stroke -> AssignedStroke in
            guard let index = fixture.pens.firstIndex(where: { $0.id == (stroke.penId ?? fixture.pen.id) }) else {
                throw ExportError.invalidDrawing
            }
            return AssignedStroke(penIndex: index, stroke: stroke)
        }
        return try data(paper: fixture.paper, pens: fixture.pens,
                        strokes: assignments, segmentCount: fixture.segmentCount)
    }

    static func write(_ fixture: PreviewFixture, to url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try data(for: fixture)
        try Task.checkCancellation()
        try data.write(to: url, options: .atomic)
    }

    static func data(paper: PreviewFixture.Paper, pens: [PreviewFixture.Pen],
                     strokes: [AssignedStroke], segmentCount: Int) throws -> Data {
        #if DRAWINGBOT_SVG
        guard paper.units == "mm", pens.count <= 64, strokes.count <= 500_000,
              (0...500_000).contains(segmentCount) else { throw ExportError.resourceLimit }

        var strings: [UInt8] = []
        func range(_ string: String) throws -> DBMSVGRange {
            let bytes = string.utf8
            guard bytes.count <= 128 else { throw ExportError.invalidDrawing }
            let range = DBMSVGRange(offset: UInt32(strings.count), count: UInt32(bytes.count))
            strings.append(contentsOf: bytes)
            return range
        }

        let penRecords = try pens.map { pen in
            try DBMSVGPen(id: range(pen.id), color: range(pen.color), width_mm: pen.widthMm)
        }
        var segments: [DBMSVGSegment] = []
        segments.reserveCapacity(segmentCount)
        var strokeRecords: [DBMSVGStroke] = []
        strokeRecords.reserveCapacity(strokes.count)
        for assigned in strokes {
            try Task.checkCancellation()
            let stroke = assigned.stroke
            guard pens.indices.contains(assigned.penIndex),
                  stroke.segments.count <= segmentCount - segments.count else {
                throw ExportError.invalidDrawing
            }
            let segmentRange = DBMSVGRange(offset: UInt32(segments.count), count: UInt32(stroke.segments.count))
            for segment in stroke.segments {
                segments.append(.init(x1: segment.x1, y1: segment.y1, x2: segment.x2, y2: segment.y2))
            }
            strokeRecords.append(try .init(id: range(stroke.id), group_id: range(stroke.groupId ?? ""),
                                           pen_index: UInt32(assigned.penIndex), segments: segmentRange))
        }
        guard segments.count == segmentCount else { throw ExportError.invalidDrawing }

        var output: OpaquePointer?
        let status = dbm_svg_export(paper.width, paper.height, penRecords, penRecords.count,
                                    strokeRecords, strokeRecords.count, segments, segments.count,
                                    strings, strings.count, &output)
        defer { dbm_svg_close(output) }
        switch status {
        case 0: break
        case 1: throw ExportError.invalidDrawing
        case 2: throw ExportError.resourceLimit
        default: throw ExportError.failed
        }
        var count = 0
        guard let output, let bytes = dbm_svg_bytes(output, &count), count > 0 else { throw ExportError.failed }
        return Data(bytes: bytes, count: count)
        #else
        throw ExportError.unavailable
        #endif
    }
}
