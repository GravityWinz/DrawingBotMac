import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
enum SourceInputCheck {
    static func main() throws {
        let image = try makeImage()
        for orientation in 1...8 {
            let jpeg = try encode(image, type: .jpeg, orientation: orientation)
            let source = try DrawingSource.decode(jpeg, name: "fixture.jpg")
            precondition(source.original == jpeg && source.orientation == orientation)
            precondition(source.widthPx == 16 && source.heightPx == 8)
            let prepared = try source.engineImage()
            let upright = try DrawingSource.decode(prepared.bytes, name: "prepared")
            precondition(upright.orientation == 1)
            precondition(upright.widthPx == (orientation >= 5 ? 8 : 16))
            precondition(upright.heightPx == (orientation >= 5 ? 16 : 8))
            precondition(source.thumbnail.width == upright.widthPx)
            precondition(source.thumbnail.height == upright.heightPx)
            precondition((prepared.bytes == jpeg) == (orientation == 1))
            let expectsRed = [1, 4, 5, 6].contains(orientation)
            precondition(isRedAtTopLeft(source.thumbnail) == expectsRed)
            precondition(isRedAtTopLeft(upright.thumbnail) == expectsRed)
        }

        let png = try encode(image, type: .png, orientation: 1)
        let source = try DrawingSource.decode(png, name: "fixture.png")
        precondition(source.mediaType == "image/png")
        let preparedPNG = try source.engineImage()
        precondition(preparedPNG.bytes == png && preparedPNG.fileExtension == "png")
        do {
            _ = try DrawingSource.decode(Data(png.prefix(20)), name: "broken.png")
            preconditionFailure("Truncated PNG accepted")
        } catch is DrawingSource.LoadError {}
        do {
            _ = try DrawingSource.decode(encode(image, type: .tiff, orientation: 1), name: "disguised.jpg")
            preconditionFailure("Unsupported image accepted")
        } catch DrawingSource.LoadError.unsupported {}

        var values = Dictionary(uniqueKeysWithValues: SketchLinesConfiguration.Setting.allCases.map {
            ($0, String($0.initial))
        })
        let configuration = try makeConfiguration(values)
        let raster = configuration.raster(sourceWidth: 1920, sourceHeight: 1080)
        precondition(raster.widthPx == 1697 && raster.heightPx == 1200)
        precondition(raster.clipRect == .init(x: 29, y: 29, width: 1639, height: 1142))
        let hit = raster.paperPoint(imageEdge: .zero, sourceWidth: 1920, sourceHeight: 1080)
        precondition(abs(hit.x - (Double(raster.imageRect.x) - 0.5) * 594 / 1696) < 1e-10)
        precondition(abs(hit.y - (Double(raster.imageRect.y) - 0.5) * 420 / 1199) < 1e-10)

        for (key, invalid) in [(SketchLinesConfiguration.Setting.seed, "9007199254740992"),
                               (.lineMaxLimit, "0"), (.minLineLength, "121")] {
            let previous = values.updateValue(invalid, forKey: key)
            do {
                _ = try makeConfiguration(values)
                preconditionFailure("Invalid setting accepted")
            } catch is SketchLinesConfiguration.InvalidInput {}
            values[key] = previous
        }
        for (margin, pen) in [("210", "0.35"), ("10", "nan"), ("inf", "1.1")] {
            do {
                _ = try makeConfiguration(values, margin: margin, pen: pen)
                preconditionFailure("Invalid dimensions or pen accepted")
            } catch is SketchLinesConfiguration.InvalidInput {}
        }

        for filename in CommandLine.arguments.dropFirst() {
            let fixture = try DrawingSource.load(URL(fileURLWithPath: filename))
            print("Imported \(fixture.name) with \(fixture.orientedWidth) × \(fixture.orientedHeight) upright pixels.")
        }
        print("Source images, orientation, and Sketch Lines input checks passed.")
    }

    static func isRedAtTopLeft(_ image: CGImage) -> Bool {
        let crop = image.cropping(to: CGRect(x: 2, y: 2, width: 1, height: 1))!
        var pixel = [UInt8](repeating: 0, count: 4)
        return pixel.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )!
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return buffer[0] > buffer[2]
        }
    }

    static func makeConfiguration(
        _ values: [SketchLinesConfiguration.Setting: String], margin: String = "10", pen: String = "0.35"
    ) throws -> SketchLinesConfiguration {
        try SketchLinesConfiguration(values: values, width: "594", height: "420", margin: margin, penWidth: pen)
    }

    static func makeImage() throws -> CGImage {
        let context = CGContext(
            data: nil, width: 16, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 8, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }

    static func encode(_ image: CGImage, type: UTType, orientation: Int) throws -> Data {
        let bytes = NSMutableData()
        let destination = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        precondition(CGImageDestinationFinalize(destination))
        return bytes as Data
    }
}
