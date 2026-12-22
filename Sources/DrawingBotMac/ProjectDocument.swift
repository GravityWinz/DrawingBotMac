import Foundation
import Darwin
#if DRAWINGBOT_PROJECT
import DrawingBotProject
#endif

// The portable Rust validator checks the v1 envelope before Swift decodes any
// source image or allocates the retained geometry.
struct ProjectDocument: Codable, Sendable {
    let projectVersion: Int
    let accepted: Accepted

    struct Accepted: Codable, Sendable {
        let runId: UUID
        let input: Input
        let engineProvenance: EngineProvenance
        let workingRaster: Raster
        let strokes: [Stroke]

        enum CodingKeys: String, CodingKey {
            case runId, input, engineProvenance, workingRaster, strokes
        }

        func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(runId.uuidString.lowercased(), forKey: .runId)
            try values.encode(input, forKey: .input)
            try values.encode(engineProvenance, forKey: .engineProvenance)
            try values.encode(workingRaster, forKey: .workingRaster)
            try values.encode(strokes, forKey: .strokes)
        }
    }

    struct Input: Codable, Sendable {
        let contractVersion: Int
        let source: Source
        let paper: Paper
        let generator: Generator
        let preset: Preset?
        let settings: [String: Setting]
        let seed: Int64
        let pens: [PreviewFixture.Pen]
    }

    struct Source: Codable, Sendable {
        let mediaType: String
        let widthPx: Int
        let heightPx: Int
        let orientation: Int
        let sha256: String
        let bytesBase64: Data
    }

    struct Paper: Codable, Sendable {
        let widthMm: Double
        let heightMm: Double
        let marginsMm: Margins
    }

    struct Margins: Codable, Sendable {
        let top: Double
        let right: Double
        let bottom: Double
        let left: Double
    }

    struct Generator: Codable, Sendable {
        let id: String
        let version: String
        let settingsSchemaVersion: Int
    }

    struct Preset: Codable, Sendable {
        let id: String
        let version: String
    }

    enum Setting: Codable, Sendable {
        case boolean(Bool), integer(Int64), number(Double), text(String)

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let boolean = try? value.decode(Bool.self) { self = .boolean(boolean) }
            else if let integer = try? value.decode(Int64.self) { self = .integer(integer) }
            else if let number = try? value.decode(Double.self) { self = .number(number) }
            else { self = .text(try value.decode(String.self)) }
        }

        func encode(to encoder: Encoder) throws {
            var value = encoder.singleValueContainer()
            switch self {
            case .boolean(let bool): try value.encode(bool)
            case .integer(let integer): try value.encode(integer)
            case .number(let number): try value.encode(number)
            case .text(let text): try value.encode(text)
            }
        }

        var fieldText: String {
            switch self {
            case .boolean(let boolean): String(boolean)
            case .integer(let integer): String(integer)
            case .number(let number): String(number)
            case .text(let text): text
            }
        }
    }

    struct Raster: Codable, Sendable {
        let widthPx: Int
        let heightPx: Int
        let clipRectPx: PreviewFixture.PixelRect
        let imageRectPx: PreviewFixture.PixelRect
    }

    struct Stroke: Codable, Sendable {
        let id: String
        let penId: String
        let groupId: String
        let provenance: Provenance
        let segments: [Endpoint]
    }

    struct Provenance: Codable, Sendable {
        let sourcePathId: String
        let assignment: String
    }

    // The v1 wire shape is exactly four binary64 values per directed segment.
    struct Endpoint: Codable, Sendable {
        let segment: PreviewFixture.Segment

        init(_ segment: PreviewFixture.Segment) { self.segment = segment }

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            segment = try .init(x1: values.decode(Double.self), y1: values.decode(Double.self),
                                x2: values.decode(Double.self), y2: values.decode(Double.self))
            guard values.isAtEnd else { throw ProjectError.invalid }
        }

        func encode(to encoder: Encoder) throws {
            var values = encoder.unkeyedContainer()
            for point in [segment.x1, segment.y1, segment.x2, segment.y2] {
                try values.encode(point == 0 ? 0 : point)
            }
        }
    }

    init(drawing: GeneratedDrawing) {
        let request = drawing.request
        let configuration = request.configuration
        let source = request.source
        let fixture = drawing.preview.fixture
        let margin = configuration.paper.marginMm
        let input = Input(
            contractVersion: 1,
            source: .init(mediaType: source.mediaType, widthPx: source.widthPx, heightPx: source.heightPx,
                          orientation: source.orientation, sha256: source.sha256, bytesBase64: source.original),
            paper: .init(widthMm: configuration.paper.widthMm, heightMm: configuration.paper.heightMm,
                         marginsMm: .init(top: margin, right: margin, bottom: margin, left: margin)),
            generator: .init(id: SketchLinesConfiguration.methodID, version: SketchLinesConfiguration.methodVersion,
                             settingsSchemaVersion: SketchLinesConfiguration.settingsSchemaVersion),
            preset: nil,
            settings: ["lineMaxLimit": .integer(Int64(configuration.lineMaxLimit)),
                       "minLineLength": .integer(Int64(configuration.minLineLength)),
                       "maxLineLength": .integer(Int64(configuration.maxLineLength))],
            seed: configuration.seed, pens: fixture.pens
        )
        let raster = fixture.workingImage
        let placement = Raster(widthPx: raster.widthPx, heightPx: raster.heightPx,
                               clipRectPx: .init(x: raster.clipLeftPx, y: raster.clipTopPx,
                                                 width: raster.plottableWidthPx, height: raster.plottableHeightPx),
                               imageRectPx: raster.imageRect)
        let strokes = fixture.strokes.map {
            Stroke(id: $0.id, penId: $0.penId ?? fixture.pen.id, groupId: $0.groupId ?? $0.id,
                   provenance: .init(sourcePathId: $0.id, assignment: "single-active-pen"),
                   segments: $0.segments.map(Endpoint.init))
        }
        projectVersion = 1
        accepted = .init(runId: request.id, input: input, engineProvenance: drawing.provenance,
                         workingRaster: placement, strokes: strokes)
    }

    func restore(name: String) throws -> AcceptedDrawing {
        let input = accepted.input
        let source = try DrawingSource.decode(input.source.bytesBase64, name: name)
        guard source.mediaType == input.source.mediaType, source.sha256 == input.source.sha256,
              source.widthPx == input.source.widthPx, source.heightPx == input.source.heightPx,
              source.orientation == input.source.orientation else { throw ProjectError.invalidSource }

        let raster = accepted.workingRaster
        let clip = raster.clipRectPx
        let working = PreviewFixture.WorkingImage(
            widthPx: raster.widthPx, heightPx: raster.heightPx,
            sourceWidthPx: source.orientedWidth, sourceHeightPx: source.orientedHeight,
            clipLeftPx: clip.x, clipTopPx: clip.y, plottableWidthPx: clip.width, plottableHeightPx: clip.height,
            storedImageRect: raster.imageRectPx
        )
        let strokes = accepted.strokes.map {
            PreviewFixture.Stroke(id: $0.id, groupId: $0.groupId, penId: $0.penId, segments: $0.segments.map(\.segment))
        }
        let fixture = PreviewFixture(
            paper: .init(width: input.paper.widthMm, height: input.paper.heightMm, units: "mm"),
            pens: input.pens, workingImage: working, source: name,
            strokes: strokes, segmentCount: strokes.reduce(0) { $0 + $1.segments.count }
        )
        return .restored(project: self, source: source, preview: try StrokePreview(fixture: fixture))
    }
}

enum AcceptedDrawing: Sendable {
    case generated(GeneratedDrawing)
    case restored(project: ProjectDocument, source: DrawingSource, preview: StrokePreview)

    var runId: UUID {
        switch self {
        case .generated(let drawing): drawing.request.id
        case .restored(let project, _, _): project.accepted.runId
        }
    }

    var source: DrawingSource {
        switch self {
        case .generated(let drawing): drawing.request.source
        case .restored(_, let source, _): source
        }
    }

    var preview: StrokePreview {
        switch self {
        case .generated(let drawing): drawing.preview
        case .restored(_, _, let preview): preview
        }
    }

    var project: ProjectDocument {
        switch self {
        case .generated(let drawing): ProjectDocument(drawing: drawing)
        case .restored(let project, _, _): project
        }
    }
}

enum ProjectError: LocalizedError {
    case unavailable, invalid, version, limit, invalidSource, writeFailed

    var errorDescription: String? {
        switch self {
        case .unavailable: "Build the project core to open or save local projects."
        case .invalid: "The project is corrupt or contains invalid fields or geometry."
        case .version: "This project uses an unsupported document version."
        case .limit: "The project exceeds the v1 resource limits."
        case .invalidSource: "The embedded source image does not match its stored metadata."
        case .writeFailed: "The project could not be written atomically."
        }
    }
}

enum ProjectStore {
    static let maximumBytes = 256 * 1024 * 1024
    #if DRAWINGBOT_PROJECT
    static let available = true
    #else
    static let available = false
    #endif

    static func validate(_ data: Data) throws {
        #if DRAWINGBOT_PROJECT
        guard data.count <= maximumBytes else { throw ProjectError.limit }
        let result = data.withUnsafeBytes {
            dbm_project_validate($0.bindMemory(to: UInt8.self).baseAddress, $0.count)
        }
        switch result {
        case 0: return
        case 2: throw ProjectError.version
        case 3: throw ProjectError.limit
        default: throw ProjectError.invalid
        }
        #else
        throw ProjectError.unavailable
        #endif
    }

    static func open(_ url: URL) throws -> AcceptedDrawing {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let resource = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard resource.isRegularFile == true, let size = resource.fileSize else { throw ProjectError.invalid }
        guard size <= maximumBytes else { throw ProjectError.limit }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount: min(256 * 1024, maximumBytes - data.count + 1)), !chunk.isEmpty {
            try Task.checkCancellation()
            guard chunk.count <= maximumBytes - data.count else { throw ProjectError.limit }
            data.append(chunk)
        }
        try validate(data)
        let project = try JSONDecoder().decode(ProjectDocument.self, from: data)
        let name = project.accepted.input.source.mediaType == "image/jpeg" ? "Source.jpg" : "Source.png"
        return try project.restore(name: name)
    }

    static func save(_ drawing: AcceptedDrawing, to url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = try encoder.encode(drawing.project)
        try validate(data)
        try Task.checkCancellation()

        var template = url.deletingLastPathComponent().appending(path: ".drawingbot-XXXXXX").path.utf8CString
        let descriptor = template.withUnsafeMutableBufferPointer { mkstemp($0.baseAddress!) }
        guard descriptor >= 0 else { throw ProjectError.writeFailed }
        let temporary = template.withUnsafeBufferPointer {
            URL(fileURLWithFileSystemRepresentation: $0.baseAddress!, isDirectory: false, relativeTo: nil)
        }
        defer { try? FileManager.default.removeItem(at: temporary) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        try Task.checkCancellation()
        let result = temporary.withUnsafeFileSystemRepresentation { from in
            url.withUnsafeFileSystemRepresentation { to in Darwin.rename(from, to) }
        }
        guard result == 0 else { throw ProjectError.writeFailed }
    }
}
