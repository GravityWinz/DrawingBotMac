import CoreGraphics
import Foundation

@main
enum PreviewFixtureCheck {
    static let fixtureName = "test.geometry.json"

    static func main() throws {
        let fixture = try decode(strokes: 2, segments: 3, geometry: """
        [
          {"id":"p-1","groupId":"g","segments":[{"x1":3,"y1":1,"x2":2,"y2":1},{"x1":1,"y1":0,"x2":10,"y2":4}]},
          {"id":"p-2","groupId":"g","segments":[{"x1":7,"y1":6,"x2":8,"y2":6}]}
        ]
        """)
        precondition(fixture.strokes.map(\.id) == ["p-1", "p-2"])
        precondition(fixture.strokes.map(\.groupId) == ["g", "g"])
        precondition(fixture.strokes[0].segments.map(\.x1) == [3, 1])
        precondition(fixture.strokes[0].segments.map(\.x2) == [2, 10])
        precondition(fixture.paper.width == 100 && fixture.pen.widthMm == 0.2)
        let drawing = try StrokePreview(fixture: fixture)
        let layer = drawing.strokeLayer!
        precondition(max(layer.width, layer.height) == 4096)
        // The line from (3, 1) to (2, 1) stays on the upper left of the page.
        let bounds = drawing.layerBounds
        let x = Int((2.5 - bounds.minX) / bounds.width * Double(layer.width))
        let y = Int((1 - bounds.minY) / bounds.height * Double(layer.height))
        precondition(alpha(layer, x: x, y: y) > 200)
        precondition(alpha(layer, x: x, y: layer.height - y - 1) == 0)


        let empty = try decode(strokes: 0, segments: 0, geometry: "[]")
        precondition(empty.strokes.isEmpty && empty.segmentCount == 0)
        let emptyDrawing = try StrokePreview(fixture: empty)
        precondition(emptyDrawing.strokeLayer == nil)

        try expect(.invalidGeometry, strokes: 1, segments: 1, geometry: """
        [{"id":"p","segments":[{"x1":0,"y1":0,"x2":101,"y2":1}]}]
        """)
        try expect(.invalidGeometry, strokes: 0, segments: 0, geometry: """
        [{"id":"p","segments":[{"x1":0,"y1":0,"x2":2,"y2":1}]}]
        """)
        try expect(.invalidGeometry, strokes: 1, segments: 1, geometry: "[]")
        try expect(.resourceLimit, strokes: 1, segments: 500_001, geometry: "[]")
        print("Preview fixture validation passed.")

        if let directory = CommandLine.arguments.dropFirst().first {
            for (name, strokes) in [("mountain-large", 2_133), ("parrot-large", 2_141)] {
                let path = URL(filePath: directory).appending(path: name + ".geometry.json")
                let fixture = try PreviewFixture.load(geometryURL: path)
                precondition(fixture.strokes.count == strokes && fixture.segmentCount == 240_000)
                print("Loaded \(name): \(strokes) strokes and \(fixture.segmentCount) segments.")
            }
        }
    }

    static func alpha(_ image: CGImage, x: Int, y: Int) -> UInt8 {
        let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!
        var color = [UInt8](repeating: 0, count: 4)
        return color.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return bytes[3]
        }
    }

    static func expect(_ expected: PreviewFixture.LoadError, strokes: Int, segments: Int, geometry: String) throws {
        do {
            _ = try decode(strokes: strokes, segments: segments, geometry: geometry)
        } catch let error as PreviewFixture.LoadError where error == expected {
            return
        }
        preconditionFailure("Expected \(expected)")
    }

    static func decode(strokes: Int, segments: Int, geometry: String) throws -> PreviewFixture {
        let metadata = """
        [{
          "geometryFile": "\(fixtureName)", "source": "images/source.jpg",
          "drawingArea": {"units":"mm","width":100,"height":80},
          "pens": [{"id":"p","color":"#111111","widthMm":0.2}],
          "measurements": {
            "strokeCount": \(strokes), "segmentCount": \(segments),
            "workingImage": {
              "widthPx":101,"heightPx":81,"sourceWidthPx":4,"sourceHeightPx":2,
              "clipLeftPx":10,"clipTopPx":10,"plottableWidthPx":81,"plottableHeightPx":61
            }
          }
        }]
        """
        return try PreviewFixture.decode(
            metadata: Data(metadata.utf8), geometry: Data(geometry.utf8), name: fixtureName
        )
    }
}
