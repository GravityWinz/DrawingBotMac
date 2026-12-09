import ImageIO
import SwiftUI

/// Immutable paper-space geometry for the drawing surface.
struct StrokePreview: Sendable {
    struct Batch: Sendable {
        let path: Path
        let paperBounds: CGRect

        init(path: Path, penWidth: Double) {
            self.path = path
            self.paperBounds = path.boundingRect.insetBy(dx: -penWidth, dy: -penWidth)
        }
    }

    let fixture: PreviewFixture
    let batches: [Batch]
    let penColor: Color

    init(fixture: PreviewFixture) throws {
        self.fixture = fixture
        let hex = UInt32(fixture.pen.color.dropFirst(), radix: 16) ?? 0
        penColor = Color(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255
        )

        var batch = Path()
        var count = 0
        var batches: [Batch] = []
        for stroke in fixture.strokes {
            try Task.checkCancellation()
            if count > 0, count + stroke.segments.count > 4096 {
                batches.append(Batch(path: batch, penWidth: fixture.pen.widthMm))
                batch = Path()
                count = 0
            }
            var previous: CGPoint?
            for segment in stroke.segments {
                let start = CGPoint(x: segment.x1, y: segment.y1)
                let end = CGPoint(x: segment.x2, y: segment.y2)
                if start != previous {
                    batch.move(to: start)
                }
                batch.addLine(to: end)
                previous = end
            }
            count += stroke.segments.count
        }
        if count > 0 { batches.append(Batch(path: batch, penWidth: fixture.pen.widthMm)) }
        self.batches = batches
    }
}

struct StrokeSurface: View {
    let drawing: StrokePreview
    let sourceImage: CGImage?
    @Binding var magnification: Double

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
                x: (size.width - paper.width * scale) / 2 + pan.width + activePan.width,
                y: (size.height - paper.height * scale) / 2 + pan.height + activePan.height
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

            let visiblePaper = CGRect(
                x: -offset.x / scale, y: -offset.y / scale,
                width: size.width / scale, height: size.height / scale
            )
            let width = drawing.fixture.pen.widthMm
            for batch in drawing.batches where batch.paperBounds.intersects(visiblePaper) {
                context.stroke(batch.path, with: .color(drawing.penColor), style: StrokeStyle(
                    lineWidth: width, lineCap: .round, lineJoin: .round
                ))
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
