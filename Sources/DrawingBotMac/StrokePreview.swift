import ImageIO
import SwiftUI

// Refer to the property wrapper explicitly on toolchains without SwiftUI macros.
typealias ViewState<Value> = SwiftUI.State<Value>

/// Immutable paper-space geometry for the drawing surface.
struct StrokePreview: Sendable {
    let fixture: PreviewFixture
    let strokeLayer: CGImage?
    let layerBounds: CGRect

    init(fixture: PreviewFixture) throws {
        self.fixture = fixture
        let pen = fixture.pen.widthMm
        // Include the round caps at the paper edges. This bitmap is display-only.
        layerBounds = CGRect(x: 0, y: 0, width: fixture.paper.width, height: fixture.paper.height)
            .insetBy(dx: -pen / 2, dy: -pen / 2)
        guard fixture.segmentCount > 0 else {
            strokeLayer = nil
            return
        }

        let bounds = layerBounds
        let longestSide = 4096.0
        let density = longestSide / max(bounds.width, bounds.height)
        let width = max(1, Int((bounds.width * density).rounded()))
        let height = max(1, Int((bounds.height * density).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { throw PreviewError.strokeLayer }
        let hex = UInt32(fixture.pen.color.dropFirst(), radix: 16) ?? 0
        context.translateBy(x: 0, y: Double(height))
        context.scaleBy(x: Double(width) / bounds.width, y: -Double(height) / bounds.height)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)
        context.setStrokeColor(
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            alpha: 1
        )
        context.setLineWidth(pen)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        var count = 0
        for stroke in fixture.strokes {
            try Task.checkCancellation()
            if count > 0, count + stroke.segments.count > 4096 {
                context.strokePath()
                count = 0
            }
            var previous: CGPoint?
            for segment in stroke.segments {
                let start = CGPoint(x: segment.x1, y: segment.y1)
                let end = CGPoint(x: segment.x2, y: segment.y2)
                if start != previous {
                    context.move(to: start)
                }
                context.addLine(to: end)
                previous = end
            }
            count += stroke.segments.count
        }
        if count > 0 { context.strokePath() }
        guard let image = context.makeImage() else { throw PreviewError.strokeLayer }
        strokeLayer = image
    }

    private enum PreviewError: LocalizedError {
        case strokeLayer

        var errorDescription: String? { "The stroke preview could not be prepared." }
    }
}

struct StrokeSurface: View {
    let drawing: StrokePreview
    let sourceImage: CGImage?
    @Binding var magnification: Double
    var replayPan = CGSize.zero

    @ViewState private var pan = CGSize.zero
    @GestureState private var activePan = CGSize.zero
    @GestureState private var activeMagnification = 1.0

    var body: some View {
        Canvas(opaque: true) { context, size in
            let viewport = CGRect(origin: .zero, size: size)
            context.fill(Path(viewport), with: .color(Color(nsColor: .windowBackgroundColor)))
            let paper = drawing.fixture.paper
            let effectiveZoom = min(max(magnification * activeMagnification, 0.25), 8)
            let scale = min(
                max(size.width - 48, 1) / paper.width,
                max(size.height - 48, 1) / paper.height
            ) * effectiveZoom
            let offset = CGPoint(
                x: (size.width - paper.width * scale) / 2 + pan.width + activePan.width + replayPan.width,
                y: (size.height - paper.height * scale) / 2 + pan.height + activePan.height + replayPan.height
            )
            context.translateBy(x: offset.x, y: offset.y)
            context.scaleBy(x: scale, y: scale)
            let page = CGRect(x: 0, y: 0, width: paper.width, height: paper.height)
            context.fill(Path(page), with: .color(.white))
            if let sourceImage {
                context.drawLayer { imageContext in
                    imageContext.opacity = 0.25
                    imageContext.clip(to: Path(page))
                    imageContext.draw(
                        Image(decorative: sourceImage, scale: 1),
                        in: drawing.fixture.sourcePlacementOnPaper
                    )
                }
            }

            if let strokeLayer = drawing.strokeLayer {
                context.draw(Image(decorative: strokeLayer, scale: 1), in: drawing.layerBounds)
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture()
            .updating($activePan) { value, state, _ in state = value.translation }
            .onEnded { value in
                pan.width += value.translation.width
                pan.height += value.translation.height
            }
        )
        .simultaneousGesture(MagnifyGesture()
            .updating($activeMagnification) { value, state, _ in state = value.magnification }
            .onEnded { value in
                let proposed = magnification * value.magnification
                magnification = min(max(proposed, 0.25), 8)
            }
        )
        .accessibilityLabel("Drawing preview")
    }
}

extension PreviewFixture {
    // The fixture writer uses V4 fit-with-padding and records the rounded clip.
    // Mirror V4's content fit and working-index to paper transform for the overlay.
    var sourcePlacementOnPaper: CGRect {
        let raster = workingImage
        let fit = min(
            Double(raster.plottableWidthPx) / Double(raster.sourceWidthPx),
            Double(raster.plottableHeightPx) / Double(raster.sourceHeightPx)
        )
        let width = max(1, Int((Double(raster.sourceWidthPx) * fit).rounded()))
        let height = max(1, Int((Double(raster.sourceHeightPx) * fit).rounded()))
        let x = raster.clipLeftPx + (raster.plottableWidthPx - width) / 2
        let y = raster.clipTopPx + (raster.plottableHeightPx - height) / 2
        let scaleX = paper.width / Double(max(1, raster.widthPx - 1))
        let scaleY = paper.height / Double(max(1, raster.heightPx - 1))
        return CGRect(
            x: (Double(x) - 0.5) * scaleX, y: (Double(y) - 0.5) * scaleY,
            width: Double(width) * scaleX, height: Double(height) * scaleY
        )
    }

    func loadOverlay(from url: URL) throws -> CGImage {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let bytes = values.fileSize, bytes <= 64 * 1024 * 1024,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              properties[kCGImagePropertyPixelWidth] as? Int == workingImage.sourceWidthPx,
              properties[kCGImagePropertyPixelHeight] as? Int == workingImage.sourceHeightPx,
              (properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1
        else { throw LoadError.invalidOverlay }

        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 3072
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw LoadError.invalidOverlay
        }
        return image
    }
}
