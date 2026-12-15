import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct DrawingSource: Sendable {
    static let allowedTypes: [UTType] = [.jpeg, .png]
    static let maximumBytes = 64 * 1024 * 1024

    let original: Data
    let name: String
    let mediaType: String
    let sha256: String
    let widthPx: Int
    let heightPx: Int
    let orientation: Int
    let thumbnail: CGImage

    var orientedWidth: Int { orientation >= 5 ? heightPx : widthPx }
    var orientedHeight: Int { orientation >= 5 ? widthPx : heightPx }

    struct EngineImage: Sendable {
        let bytes: Data
        let fileExtension: String
    }

    enum LoadError: LocalizedError {
        case unsupported, unreadable, limit, normalization

        var errorDescription: String? {
            switch self {
            case .unsupported: "Choose a single-frame JPEG or PNG image."
            case .unreadable: "The image could not be read or decoded."
            case .limit: "Use an image under 64 MiB with at most 32 million pixels and 8,192 pixels per side."
            case .normalization: "The upright copy for the drawing engine could not be prepared."
            }
        }
    }

    static func load(_ url: URL) throws -> Self {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let resource = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard resource.isRegularFile == true else { throw LoadError.unreadable }
        guard let size = resource.fileSize, size <= maximumBytes else { throw LoadError.limit }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var data = Data()
        while let chunk = try handle.read(upToCount: min(256 * 1024, maximumBytes - data.count + 1)),
              !chunk.isEmpty {
            try Task.checkCancellation()
            guard chunk.count <= maximumBytes - data.count else { throw LoadError.limit }
            data.append(chunk)
        }
        return try decode(data, name: url.lastPathComponent)
    }

    static func decode(_ bytes: Data, name: String) throws -> Self {
        guard bytes.count <= maximumBytes else { throw LoadError.limit }
        let source = try imageSource(bytes)
        guard let type = CGImageSourceGetType(source).map({ $0 as String }),
              let supported = allowedTypes.first(where: { $0.identifier == type }),
              CGImageSourceGetCount(source) == 1, let mediaType = supported.preferredMIMEType
        else { throw LoadError.unsupported }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw LoadError.unreadable }
        guard (1...8192).contains(width), (1...8192).contains(height), width * height <= 32_000_000
        else { throw LoadError.limit }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        guard (1...8).contains(orientation) else { throw LoadError.unreadable }

        let thumbnail = try uprightImage(source, maximumSide: 1024)
        return Self(
            original: bytes, name: name, mediaType: mediaType,
            sha256: SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(),
            widthPx: width, heightPx: height, orientation: orientation, thumbnail: thumbnail
        )
    }

    func engineImage() throws -> EngineImage {
        if orientation == 1 {
            return EngineImage(bytes: original, fileExtension: mediaType == "image/jpeg" ? "jpg" : "png")
        }

        let image = try Self.uprightImage(Self.imageSource(original), maximumSide: max(widthPx, heightPx))
        guard image.width == orientedWidth, image.height == orientedHeight else { throw LoadError.normalization }
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
        else { throw LoadError.normalization }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw LoadError.normalization }
        guard bytes.length <= Self.maximumBytes else { throw LoadError.limit }
        return EngineImage(bytes: bytes as Data, fileExtension: "png")
    }

    private static func imageSource(_ bytes: Data) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw LoadError.unreadable }
        return source
    }

    private static func uprightImage(_ source: CGImageSource, maximumSide: Int) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumSide
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              CGImageSourceGetStatus(source) == .statusComplete,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { throw LoadError.unreadable }
        return image
    }
}
