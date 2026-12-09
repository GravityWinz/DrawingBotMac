import CryptoKit
import Foundation

enum ProbeError: Error, Equatable {
    case invalidInput
    case sourceUnavailable
    case resourceLimit
    case engineFailed
    case invalidGeometry
    case usage
}

struct ProbeSegment {
    let x1: Double
    let y1: Double
    let x2: Double
    let y2: Double
    let strokeIndex: UInt32
    let segmentOffset: UInt32
}

protocol PlotStream {
    func next(_ consume: (ProbeSegment) throws -> Void) throws -> Int
}

@main
struct Probe {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw ProbeError.usage }
        let image = CommandLine.arguments[1]
        try expect(.sourceUnavailable) { _ = try openPlot(path: image + "/missing.jpg", limit: 1200) }
        try expect(.invalidInput) { _ = try openPlot(path: image, limit: 0) }
        // A 240,000-segment fixture exercises multiple batches and partial final fills.
        let first = try fingerprint(path: image)
        let second = try fingerprint(path: image)
        guard first == second else { throw ProbeError.invalidGeometry }
        print(first)
    }

    private static func expect(_ expected: ProbeError, action: () throws -> Void) throws {
        do {
            try action()
        } catch let error as ProbeError where error == expected {
            return
        }
        throw ProbeError.engineFailed
    }

    private static func fingerprint(path: String) throws -> String {
        let stream = try openPlot(path: path, limit: 240_000)
        var digest = SHA256()
        var previous: ProbeSegment?
        var strokeCount = 0
        var segmentCount = 0
        var batches = 0

        func append<T: FixedWidthInteger>(_ value: T) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { digest.update(bufferPointer: $0) }
        }

        while try stream.next({ segment in
            guard (0...594).contains(segment.x1), (0...594).contains(segment.x2),
                  (0...420).contains(segment.y1), (0...420).contains(segment.y2)
            else { throw ProbeError.invalidGeometry }

            if let previous, previous.strokeIndex == segment.strokeIndex {
                guard segment.segmentOffset == previous.segmentOffset + 1 else {
                    throw ProbeError.invalidGeometry
                }
            } else {
                guard segment.strokeIndex == UInt32(strokeCount), segment.segmentOffset == 0 else {
                    throw ProbeError.invalidGeometry
                }
                strokeCount += 1
            }

            append(segment.x1.bitPattern)
            append(segment.y1.bitPattern)
            append(segment.x2.bitPattern)
            append(segment.y2.bitPattern)
            append(segment.strokeIndex)
            append(segment.segmentOffset)
            previous = segment
            segmentCount += 1
        }) > 0 {
            batches += 1
        }

        guard segmentCount > 0, try stream.next({ _ in throw ProbeError.invalidGeometry }) == 0 else {
            throw ProbeError.invalidGeometry
        }
        let fingerprint = digest.finalize().map { String(format: "%02x", $0) }.joined()
        return "\(strokeCount) strokes, \(segmentCount) segments, \(batches) batches, SHA-256 \(fingerprint)"
    }
}
