import Foundation

struct SketchLinesConfiguration: Sendable {
    enum Setting: String, CaseIterable, Identifiable, Sendable {
        case lineMaxLimit, minLineLength, maxLineLength, seed

        var id: Self { self }

        var label: String {
            switch self {
            case .lineMaxLimit: "Segment limit"
            case .minLineLength: "Minimum line length (px)"
            case .maxLineLength: "Maximum line length (px)"
            case .seed: "Seed"
            }
        }

        var initial: Int64 {
            switch self {
            case .lineMaxLimit: 240_000
            case .minLineLength: 5
            case .maxLineLength: 120
            case .seed: 0
            }
        }

        var range: ClosedRange<Int64> {
            switch self {
            case .lineMaxLimit: 1...500_000
            case .minLineLength, .maxLineLength: 1...3072
            case .seed: -9_007_199_254_740_991...9_007_199_254_740_991
            }
        }
    }

    struct Paper: Sendable {
        let widthMm: Double
        let heightMm: Double
        let marginMm: Double
    }

    struct Pen: Sendable {
        let id = "black"
        let color = "#111111"
        let widthMm: Double
    }

    struct PixelRect: Equatable, Sendable {
        let x: Int
        let y: Int
        let width: Int
        let height: Int
    }

    struct Raster: Sendable {
        let widthPx: Int
        let heightPx: Int
        let imageRect: PixelRect
        let clipRect: PixelRect
        let paper: Paper

        func paperPoint(imageEdge point: CGPoint, sourceWidth: Int, sourceHeight: Int) -> CGPoint {
            let indexX = Double(imageRect.x) + point.x * Double(imageRect.width) / Double(sourceWidth) - 0.5
            let indexY = Double(imageRect.y) + point.y * Double(imageRect.height) / Double(sourceHeight) - 0.5
            return CGPoint(
                x: indexX * paper.widthMm / Double(max(widthPx - 1, 1)),
                y: indexY * paper.heightMm / Double(max(heightPx - 1, 1))
            )
        }
    }

    static let methodID = "sketch-lines"
    static let methodVersion = "1"
    static let settingsSchemaVersion = 1
    static let plottingResolution = 1.0
    static let importDPI = 150.0

    let lineMaxLimit: Int
    let minLineLength: Int
    let maxLineLength: Int
    let seed: Int64
    let paper: Paper
    let pen: Pen

    init(values: [Setting: String], width: String, height: String, margin: String, penWidth: String) throws {
        func setting(_ key: Setting) throws -> Int64 {
            guard let raw = values[key], let value = Int64(raw), key.range.contains(value) else {
                throw InvalidInput(message: "\(key.label) must be a whole number from \(key.range.lowerBound) to \(key.range.upperBound).")
            }
            return value
        }

        lineMaxLimit = Int(try setting(.lineMaxLimit))
        minLineLength = Int(try setting(.minLineLength))
        maxLineLength = Int(try setting(.maxLineLength))
        seed = try setting(.seed)
        guard minLineLength <= maxLineLength else {
            throw InvalidInput(message: "Minimum line length must be at most the maximum.")
        }
        guard let width = Double(width), (1...10_000).contains(width),
              let height = Double(height), (1...10_000).contains(height),
              let margin = Double(margin), margin >= 0,
              width - 2 * margin >= 1, height - 2 * margin >= 1
        else { throw InvalidInput(message: "Use paper sides from 1 to 10,000 mm and margins that leave at least 1 mm on both axes.") }
        guard let penWidth = Double(penWidth), (0.05...5).contains(penWidth) else {
            throw InvalidInput(message: "Pen width must be from 0.05 to 5 mm.")
        }
        paper = Paper(widthMm: width, heightMm: height, marginMm: margin)
        pen = Pen(widthMm: penWidth)
    }

    // Predict the selected V4 profile before generation. The result's reported raster
    // remains authoritative once the engine has run.
    func raster(sourceWidth: Int, sourceHeight: Int) -> Raster {
        let density = Self.plottingResolution / pen.widthMm
        let rawWidth = max(1, (paper.widthMm * density).rounded())
        let rawHeight = max(1, (paper.heightMm * density).rounded())
        let reduction = min(1, 3072 / max(rawWidth, rawHeight))
        let width = max(1, Int((rawWidth * reduction).rounded()))
        let height = max(1, Int((rawHeight * reduction).rounded()))
        let inset = Int((paper.marginMm * density * reduction).rounded())
        let clipWidth = min(max(1, width - 2 * inset),
                            max(1, Int(((paper.widthMm - 2 * paper.marginMm) * density * reduction).rounded())))
        let clipHeight = min(max(1, height - 2 * inset),
                             max(1, Int(((paper.heightMm - 2 * paper.marginMm) * density * reduction).rounded())))
        let fit = min(Double(clipWidth) / Double(sourceWidth), Double(clipHeight) / Double(sourceHeight))
        let imageWidth = max(1, Int((Double(sourceWidth) * fit).rounded()))
        let imageHeight = max(1, Int((Double(sourceHeight) * fit).rounded()))
        return Raster(
            widthPx: width, heightPx: height,
            imageRect: PixelRect(x: inset + (clipWidth - imageWidth) / 2, y: inset + (clipHeight - imageHeight) / 2,
                                 width: imageWidth, height: imageHeight),
            clipRect: PixelRect(x: inset, y: inset, width: clipWidth, height: clipHeight),
            paper: paper
        )
    }

    struct InvalidInput: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
