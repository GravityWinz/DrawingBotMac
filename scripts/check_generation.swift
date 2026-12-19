import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Darwin
import CryptoKit
#if DRAWINGBOT_ENGINE
import DrawingBotBridge
#endif

@main
struct GenerationCheck {
    @MainActor
    static func main() async throws {
        let source = try syntheticSource()
        let request = try makeRequest(source)
        let controller = GenerationController { request, publish in
            if request.configuration.seed == 99 { throw GenerationError.engine }
            if request.configuration.seed == 42 {
                Thread.sleep(forTimeInterval: 0.05)
                // Simulate a worker publishing a late result after cancellation.
            }
            publish(.progress(.init(stage: .generation, fraction: 0.5)))
            return try syntheticDrawing(request)
        }
        controller.submit(request)
        await terminal(controller)
        precondition(controller.candidate?.request.id == request.id && controller.accepted == nil)
        controller.accept()
        let accepted = controller.accepted?.request.id
        precondition(accepted == request.id)
        controller.submit(try makeRequest(source, seed: 42))
        controller.cancel()
        await terminal(controller)
        precondition(controller.candidate == nil && controller.accepted?.request.id == accepted)
        controller.submit(try makeRequest(source, seed: 42))
        let replacement = try makeRequest(source, seed: 17)
        controller.submit(replacement)
        await terminal(controller)
        precondition(controller.candidate?.request.id == replacement.id && controller.accepted?.request.id == accepted)
        controller.submit(try makeRequest(source, seed: 99))
        await terminal(controller)
        guard case .failed = controller.phase else { fatalError("Expected failure") }
        precondition(controller.accepted?.request.id == accepted && controller.candidate == nil)
        controller.submit(try makeRequest(source, seed: 42))
        controller.close()
        await terminal(controller)
        precondition(controller.candidate == nil && controller.accepted == nil && controller.partial == nil)
        print("Generation lifecycle checks passed.")

        let arguments = CommandLine.arguments.dropFirst()
        let geometryOnly = arguments.first == "--geometry-only"
        for path in geometryOnly ? arguments.dropFirst() : arguments {
            let request = try makeRequest(DrawingSource.load(URL(fileURLWithPath: path)))
            let controller = GenerationController()
            controller.submit(request)
            await terminal(controller)
            guard let result = controller.candidate else {
                if case .failed(let message) = controller.phase { fatalError(message) }
                fatalError("Missing candidate")
            }
            print("\(request.source.name): \(result.preview.fixture.strokes.count) strokes, \(result.preview.fixture.segmentCount) segments")
            precondition(result.preview.fixture.segmentCount >= 100_000)
            print("Geometry SHA-256 \(fingerprint(result.preview.fixture))")
            if geometryOnly { continue }
            controller.accept()
            try await Task.sleep(for: .seconds(2))
            let baseline = footprint()
            var peak = baseline
            var latencies: [Double] = []
            for stage in [GenerationProgress.Stage.preparation, .generation, .transfer, .preview] {
                for _ in 0..<5 {
                    controller.submit(try makeRequest(request.source))
                    let deadline = ContinuousClock.now.advanced(by: .seconds(60))
                    while controller.isWorking {
                        peak = max(peak, footprint())
                        if case .running(let progress) = controller.phase, progress.stage == stage {
                            // Give decode a chance to enter the engine after initial submission.
                            if stage == .preparation { try await Task.sleep(for: .milliseconds(20)) }
                            let start = ContinuousClock.now
                            controller.cancel()
                            await terminal(controller)
                            let duration = start.duration(to: .now).components
                            let ms = Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15
                            latencies.append(ms)
                            precondition(controller.accepted?.request.id == request.id && controller.candidate == nil)
                            print("\(stage.rawValue): \(ms) ms")
                            break
                        }
                        precondition(ContinuousClock.now < deadline)
                        try await Task.sleep(for: .milliseconds(1))
                    }
                }
            }
            try await Task.sleep(for: .seconds(2))
            let sorted = latencies.sorted()
            let p95 = sorted.isEmpty ? 0 : sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
            print("Cancellation observations: \(latencies.count), p95 \(p95) ms, max \(latencies.max() ?? 0) ms")
            print("Physical footprint accepted baseline: \(baseline / 1_048_576) MiB, peak during cycles: \(peak / 1_048_576) MiB, retained: \(footprint() / 1_048_576) MiB")
            #if DRAWINGBOT_ENGINE
            try checkEngineCheckpoints(path)
            #endif
            controller.close()
        }
    }

    static func fingerprint(_ fixture: PreviewFixture) -> String {
        var digest = SHA256()
        func append<T: FixedWidthInteger>(_ value: T) {
            var bits = value.littleEndian
            withUnsafeBytes(of: &bits) { digest.update(bufferPointer: $0) }
        }
        for (index, stroke) in fixture.strokes.enumerated() {
            for (offset, segment) in stroke.segments.enumerated() {
                append(segment.x1.bitPattern)
                append(segment.y1.bitPattern)
                append(segment.x2.bitPattern)
                append(segment.y2.bitPattern)
                append(UInt32(index))
                append(UInt32(offset))
            }
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        precondition(status == KERN_SUCCESS)
        return info.phys_footprint
    }

    #if DRAWINGBOT_ENGINE
    static func checkEngineCheckpoints(_ path: String) throws {
        for stage in [UInt32(DBM_SEED_SEARCH), UInt32(DBM_GENERATION)] {
            for _ in 0..<5 {
                var settings = DBMSettings(width_mm: 594, height_mm: 420, margin_mm: 10, pen_width_mm: 0.2,
                                           seed: 0, line_limit: 240_000, min_length: 5, max_length: 120)
                var handle: OpaquePointer?
                var info = DBMPlotInfo()
                var target = stage
                let code = path.withCString { file in
                    withUnsafeMutablePointer(to: &target) { context in
                        dbm_run_open(file, &settings, { context, current, count in
                            guard let context else { return 1 }
                            return current == context.assumingMemoryBound(to: UInt32.self).pointee && count > 100 ? 1 : 0
                        }, context, &handle, &info)
                    }
                }
                precondition(code == DBM_CANCELLED && handle == nil && info.segment_count == 0)
            }
            print("Five engine cancellations at checkpoint stage \(stage) returned no handle.")
        }
    }
    #endif

    @MainActor static func terminal(_ controller: GenerationController) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(120))
        while controller.isWorking {
            precondition(ContinuousClock.now < deadline, "Worker did not finish")
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    static func makeRequest(_ source: DrawingSource, seed: Int = 0) throws -> GenerationRequest {
        var values = Dictionary(uniqueKeysWithValues: SketchLinesConfiguration.Setting.allCases.map { ($0, String($0.initial)) })
        values[.seed] = String(seed)
        let config = try SketchLinesConfiguration(values: values, width: "594", height: "420", margin: "10", penWidth: "0.20")
        return .init(source: source, configuration: config)
    }

    static func syntheticDrawing(_ request: GenerationRequest) throws -> GeneratedDrawing {
        let fixture = PreviewFixture(
            paper: .init(width: 594, height: 420, units: "mm"),
            pen: .init(id: "black", color: "#111111", widthMm: 0.2),
            workingImage: .init(widthPx: 16, heightPx: 16, sourceWidthPx: 1, sourceHeightPx: 1,
                                clipLeftPx: 0, clipTopPx: 0, plottableWidthPx: 16, plottableHeightPx: 16),
            source: request.source.name, strokes: [], segmentCount: 0)
        return .init(request: request, provenance: .init(referenceCommit: "", dirty: false, buildInputsSha256: ""),
                     preview: try StrokePreview(fixture: fixture))
    }

    static func syntheticSource() throws -> DrawingSource {
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let bytes = NSMutableData()
        let destination = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(destination))
        return try DrawingSource.decode(bytes as Data, name: "test.png")
    }
}
