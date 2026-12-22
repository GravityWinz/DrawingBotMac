import Foundation

struct PreviewFixture: Sendable {
    let paper: Paper
    let pens: [Pen]
    var pen: Pen { pens[0] }
    let workingImage: WorkingImage
    let source: String
    let strokes: [Stroke]
    let segmentCount: Int

    init(paper: Paper, pen: Pen, workingImage: WorkingImage, source: String, strokes: [Stroke], segmentCount: Int) {
        self.init(paper: paper, pens: [pen], workingImage: workingImage, source: source, strokes: strokes, segmentCount: segmentCount)
    }

    init(paper: Paper, pens: [Pen], workingImage: WorkingImage, source: String, strokes: [Stroke], segmentCount: Int) {
        self.paper = paper
        self.pens = pens
        self.workingImage = workingImage
        self.source = source
        self.strokes = strokes
        self.segmentCount = segmentCount
    }

    struct Paper: Decodable, Sendable {
        let width: Double
        let height: Double
        let units: String
    }

    struct Pen: Codable, Sendable {
        let id: String
        let color: String
        let widthMm: Double
    }

    struct Segment: Decodable, Sendable {
        let x1: Double
        let y1: Double
        let x2: Double
        let y2: Double
    }

    struct Stroke: Sendable {
        let id: String
        let groupId: String?
        var penId: String? = nil
        let segments: [Segment]
    }

    struct PixelRect: Codable, Sendable {
        let x: Int
        let y: Int
        let width: Int
        let height: Int
    }

    struct WorkingImage: Decodable, Sendable {
        let widthPx: Int
        let heightPx: Int
        let sourceWidthPx: Int
        let sourceHeightPx: Int
        let clipLeftPx: Int
        let clipTopPx: Int
        let plottableWidthPx: Int
        let plottableHeightPx: Int
        var storedImageRect: PixelRect? = nil

        var imageRect: PixelRect {
            if let storedImageRect { return storedImageRect }
            let fit = min(Double(plottableWidthPx) / Double(sourceWidthPx),
                          Double(plottableHeightPx) / Double(sourceHeightPx))
            let width = max(1, Int((Double(sourceWidthPx) * fit).rounded()))
            let height = max(1, Int((Double(sourceHeightPx) * fit).rounded()))
            return .init(x: clipLeftPx + (plottableWidthPx - width) / 2,
                         y: clipTopPx + (plottableHeightPx - height) / 2, width: width, height: height)
        }
    }

    enum LoadError: LocalizedError, Equatable {
        case missingCase
        case invalidMetadata
        case invalidGeometry
        case invalidOverlay
        case resourceLimit

        var errorDescription: String? {
            switch self {
            case .missingCase: "No unique fixture entry matches the selected geometry file."
            case .invalidMetadata: "The fixture has invalid paper, pen, or raster settings."
            case .invalidGeometry: "The fixture has invalid geometry or inconsistent counts."
            case .invalidOverlay: "Choose the original source image with the fixture’s dimensions and upright orientation."
            case .resourceLimit: "The fixture exceeds the preview input limits."
            }
        }
    }

    static func load(geometryURL: URL) throws -> Self {
        let metadataURL = geometryURL.deletingLastPathComponent().appending(path: "measurements.json")
        let metadata = try readFixtureFile(metadataURL, maximumBytes: 1024 * 1024)
        let metadataEntry = try readMetadata(metadata, name: geometryURL.lastPathComponent)
        let geometry = try readFixtureFile(geometryURL, maximumBytes: 64 * 1024 * 1024)
        return try decode(metadataEntry, geometry: geometry)
    }

    static func decode(metadata: Data, geometry: Data, name: String) throws -> Self {
        try decode(readMetadata(metadata, name: name), geometry: geometry)
    }

    private struct Metadata: Decodable {
        let geometryFile: String
        let source: String
        let drawingArea: Paper
        let pens: [Pen]
        let measurements: Measurements

        struct Measurements: Decodable {
            let workingImage: WorkingImage
            let strokeCount: Int
            let segmentCount: Int
        }
    }

    private static func readMetadata(_ data: Data, name: String) throws -> Metadata {
        let entries = try JSONDecoder().decode([Metadata].self, from: data)
        let matches = entries.filter { $0.geometryFile == name }
        guard let metadata = matches.first, matches.count == 1 else { throw LoadError.missingCase }

        let paper = metadata.drawingArea
        let raster = metadata.measurements.workingImage
        guard paper.units == "mm", (1...10_000).contains(paper.width), (1...10_000).contains(paper.height),
              let pen = metadata.pens.first, metadata.pens.count == 1,
              validID(pen.id), validColor(pen.color), (0.05...5).contains(pen.widthMm),
              (1...3072).contains(raster.widthPx), (1...3072).contains(raster.heightPx),
              (1...8192).contains(raster.sourceWidthPx), (1...8192).contains(raster.sourceHeightPx),
              raster.sourceWidthPx * raster.sourceHeightPx <= 32_000_000,
              (0..<raster.widthPx).contains(raster.clipLeftPx), (0..<raster.heightPx).contains(raster.clipTopPx),
              (1...(raster.widthPx - raster.clipLeftPx)).contains(raster.plottableWidthPx),
              (1...(raster.heightPx - raster.clipTopPx)).contains(raster.plottableHeightPx)
        else { throw LoadError.invalidMetadata }

        let counts = metadata.measurements
        guard (0...500_000).contains(counts.segmentCount), (0...counts.segmentCount).contains(counts.strokeCount)
        else { throw LoadError.resourceLimit }
        return metadata
    }

    private static func decode(_ metadata: Metadata, geometry: Data) throws -> Self {
        let decoder = JSONDecoder()
        let parsed = try decoder.decode(Geometry.self, from: geometry, configuration: metadata)

        return Self(
            paper: metadata.drawingArea, pen: metadata.pens[0],
            workingImage: metadata.measurements.workingImage, source: metadata.source,
            strokes: parsed.strokes, segmentCount: metadata.measurements.segmentCount
        )
    }

    private struct Geometry: DecodableWithConfiguration {
        enum StrokeKey: String, CodingKey {
            case id, groupId, segments
        }

        let strokes: [Stroke]

        init(from decoder: Decoder, configuration metadata: Metadata) throws {
            let limits = metadata.measurements
            var input = try decoder.unkeyedContainer()
            var strokes: [Stroke] = []
            var ids: Set<String> = []
            var segmentsRead = 0
            while !input.isAtEnd {
                guard strokes.count < limits.strokeCount else { throw LoadError.invalidGeometry }
                if strokes.count.isMultiple(of: 64) { try Task.checkCancellation() }
                let path = try input.nestedContainer(keyedBy: StrokeKey.self)
                let id = try path.decode(String.self, forKey: .id)
                let group = try path.decodeIfPresent(String.self, forKey: .groupId)
                guard validID(id), ids.insert(id).inserted, group.map(validID) ?? true
                else { throw LoadError.invalidGeometry }

                var raw = try path.nestedUnkeyedContainer(forKey: .segments)
                var segments: [Segment] = []
                while !raw.isAtEnd {
                    guard segmentsRead < limits.segmentCount else { throw LoadError.invalidGeometry }
                    if segmentsRead.isMultiple(of: 4096) { try Task.checkCancellation() }
                    let segment = try raw.decode(Segment.self)
                    let paper = metadata.drawingArea
                    guard (0...paper.width).contains(segment.x1), (0...paper.width).contains(segment.x2),
                          (0...paper.height).contains(segment.y1), (0...paper.height).contains(segment.y2)
                    else { throw LoadError.invalidGeometry }
                    segments.append(segment)
                    segmentsRead += 1
                }
                guard !segments.isEmpty else { throw LoadError.invalidGeometry }
                strokes.append(Stroke(id: id, groupId: group, segments: segments))
            }
            guard strokes.count == limits.strokeCount, segmentsRead == limits.segmentCount
            else { throw LoadError.invalidGeometry }
            self.strokes = strokes
        }
    }

    private static func validID(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 128
    }

    private static func validColor(_ value: String) -> Bool {
        let bytes = value.utf8
        return bytes.count == 7 && bytes.first == 35 && bytes.dropFirst().allSatisfy {
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }
    }

    private static func readFixtureFile(_ url: URL, maximumBytes: Int) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= maximumBytes
        else { throw LoadError.resourceLimit }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var contents = Data()
        while let chunk = try handle.read(upToCount: min(256 * 1024, maximumBytes - contents.count + 1)),
              !chunk.isEmpty
        {
            try Task.checkCancellation()
            guard chunk.count <= maximumBytes - contents.count else { throw LoadError.resourceLimit }
            contents.append(chunk)
        }
        return contents
    }
}
