// Release replay of the same controller, native engine, stroke preview, SVG,
// and project store used by the application. Run one process per fixture.
import Foundation
import Darwin
import CryptoKit
import os
import DrawingBotBridge

private let signposter = OSSignposter(subsystem: "DrawingBotMac", category: "Capability")

@main
struct CapabilityCheck {
    @MainActor static func main() async throws {
        guard (3...4).contains(CommandLine.arguments.count) else { throw Failure("Expected source and output folder") }
        let input = URL(filePath: CommandLine.arguments[1])
        let output = URL(filePath: CommandLine.arguments[2])
        let project = output.appending(path: "accepted.drawingbot.json")
        let svg = output.appending(path: "accepted.svg")
        let reopenedSVG = output.appending(path: "reopened.svg")
        let state = GenerationController()
        let sample = Footprint()
        let sampler = Task { @MainActor in
            while !Task.isCancelled {
                sample.record()
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        defer { sampler.cancel() }
        try await Task.sleep(for: .seconds(2))
        let idle = sample.current
        sample.reset()
        let source = try DrawingSource.load(input)
        let settings = Dictionary(uniqueKeysWithValues: SketchLinesConfiguration.Setting.allCases.map { ($0, String($0.initial)) })
        let configuration = try SketchLinesConfiguration(values: settings, width: "594", height: "420", margin: "10", penWidth: "0.20")
        if CommandLine.arguments.last == "--seed-only" {
            // Load the acceptance from the completed benchmark. No generator is
            // needed to establish this baseline.
            let accepted = try await Task.detached { try ProjectStore.open(project) }.value
            _ = try await seedCancellations(source: source, configuration: configuration, accepted: accepted)
            return
        }
        var digest: String?
        var expectedSegments = 0
        var expectedStrokes = 0
        var geometryPayloadBytes = 0
        var generationTimes: [Double] = []

        for run in 0...5 {
            let interval = signposter.beginInterval("Complete run", id: signposter.makeSignpostID())
            let started = ContinuousClock.now
            state.submit(.init(source: source, configuration: configuration))
            try await terminal(state)
            let generationTime = milliseconds(started.duration(to: .now))
            guard let candidate = state.candidate else { throw Failure("No completed candidate") }
            state.accept()
            guard let drawing = state.accepted else { throw Failure("No accepted drawing") }

            let exportStart = ContinuousClock.now
            let fingerprint = try await Task.detached(priority: .userInitiated) {
                try SVGExport.write(drawing.preview.fixture, to: svg)
                return fingerprint(drawing.preview.fixture)
            }.value
            let exportTime = milliseconds(exportStart.duration(to: .now))
            let saveStart = ContinuousClock.now
            let restored = try await Task.detached(priority: .userInitiated) {
                try ProjectStore.save(drawing, to: project)
                return try ProjectStore.open(project)
            }.value
            let projectTime = milliseconds(saveStart.duration(to: .now))
            let matches = try await Task.detached(priority: .userInitiated) {
                try SVGExport.write(restored.preview.fixture, to: reopenedSVG)
                return try Data(contentsOf: svg) == Data(contentsOf: reopenedSVG)
                    && restored.source.original == source.original
                    && restored.runId == drawing.runId
            }.value
            guard matches else { throw Failure("Reopened SVG or original source differs") }
            guard digest == nil || digest == fingerprint else { throw Failure("Geometry changed between runs") }
            digest = fingerprint
            expectedSegments = candidate.preview.fixture.segmentCount
            expectedStrokes = candidate.preview.fixture.strokes.count
            let identifiers = candidate.preview.fixture.strokes.reduce(0) {
                $0 + $1.id.utf8.count + ($1.groupId?.utf8.count ?? 0)
            }
            let batchCount = (expectedSegments + 4095) / 4096 + 1
            geometryPayloadBytes = expectedSegments * MemoryLayout<DBMSegment>.stride
                + identifiers + expectedStrokes * 2 * MemoryLayout<DBMBytes>.stride
                + MemoryLayout<DBMPlotInfo>.stride + batchCount * MemoryLayout<Int>.stride
            guard expectedSegments >= 100_000 else { throw Failure("Large drawing target missed") }
            state.restore(restored)
            signposter.endInterval("Complete run", interval)
            if run > 0 { generationTimes.append(generationTime) }
            let sizes = try [svg, project].map {
                try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            }
            print("run=\(run) generation_ms=\(generationTime) export_and_hash_ms=\(exportTime) project_roundtrip_ms=\(projectTime) svg_bytes=\(sizes[0]) project_bytes=\(sizes[1]) sha256=\(fingerprint)")
            fflush(nil)
        }
        sample.record()
        let peak = sample.peak
        try await Task.sleep(for: .seconds(2))
        let acceptedBaseline = sample.current
        guard let accepted = state.accepted else { throw Failure("Missing accepted baseline") }
        sample.reset()
        var latencies: [Double] = []
        for stage in [GenerationProgress.Stage.preparation, .generation, .transfer, .preview] {
            var observed = 0
            for _ in 0..<5 {
                state.submit(.init(source: source, configuration: configuration))
                let deadline = ContinuousClock.now.advanced(by: .seconds(90))
                while state.isWorking {
                    if case .running(let progress) = state.phase, progress.stage == stage {
                        if stage == .preparation { try await Task.sleep(for: .milliseconds(20)) }
                        let interval = signposter.beginInterval("Cancel request to terminal", id: signposter.makeSignpostID())
                        let start = ContinuousClock.now
                        state.cancel()
                        try await terminal(state)
                        signposter.endInterval("Cancel request to terminal", interval)
                        let latency = milliseconds(start.duration(to: .now))
                        if stage != .preview { latencies.append(latency) }
                        observed += 1
                        guard state.accepted?.runId == accepted.runId && state.candidate == nil else { throw Failure("Acceptance changed on cancel") }
                        print("cancel_stage=\(stage.rawValue) latency_ms=\(latency)")
                        break
                    }
                    guard ContinuousClock.now < deadline else { throw Failure("Stage timeout") }
                    try await Task.sleep(for: .milliseconds(1))
                }
            }
            print("cancel_stage=\(stage.rawValue) observed=\(observed)")
            fflush(nil)
        }
        try await Task.sleep(for: .seconds(2))
        let retained = sample.current
        let cancelPeak = sample.peak
        let seedLatencies = try await seedCancellations(source: source, configuration: configuration, accepted: accepted)
        let sorted = (latencies + seedLatencies).sorted()
        let p95 = sorted.isEmpty ? 0 : sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
        print("summary strokes=\(expectedStrokes) segments=\(expectedSegments) endpoint_records=\(expectedSegments * 2) packed_endpoint_bytes=\(expectedSegments * 32) segment_record_bytes=\(expectedSegments * 40) geometry_payload_bytes=\(geometryPayloadBytes) idle_bytes=\(idle) peak_bytes=\(peak) accepted_baseline_bytes=\(acceptedBaseline) cancel_peak_bytes=\(cancelPeak) retained_bytes=\(retained) generation_median_ms=\(generationTimes.sorted()[2]) required_cancellation_count=\(sorted.count) cancellation_p95_ms=\(p95) cancellation_max_ms=\(sorted.last ?? 0)")
        if sorted.count != 20 {
            print("incomplete cancellation coverage: expected five samples in each required phase")
        }
        fflush(nil)
        state.close()
    }

    @MainActor static func seedCancellations(source: DrawingSource, configuration: SketchLinesConfiguration,
                                             accepted: AcceptedDrawing) async throws -> [Double] {
        let checkpoint = CheckpointObservation()
        let state = GenerationController { request, publish in
            try NativeGeneration.run(request, publish: publish, observeCheckpoint: { checkpoint.update($0) })
        }
        state.restore(accepted)
        var latencies: [Double] = []
        defer { state.close() }
        for _ in 0..<10 where latencies.count < 5 {
            checkpoint.update(0)
            state.submit(.init(source: source, configuration: configuration))
            let deadline = ContinuousClock.now.advanced(by: .seconds(60))
            while state.isWorking {
                if checkpoint.stage == UInt32(DBM_SEED_SEARCH) {
                    let start = ContinuousClock.now
                    let interval = signposter.beginInterval("Seed cancel request to terminal", id: signposter.makeSignpostID())
                    state.cancel()
                    try await terminal(state)
                    signposter.endInterval("Seed cancel request to terminal", interval)
                    guard state.accepted?.runId == accepted.runId && state.candidate == nil else { throw Failure("Acceptance changed on seed cancel") }
                    let latency = milliseconds(start.duration(to: .now))
                    print("cancel_stage=Seed search latency_ms=\(latency)")
                    fflush(nil)
                    latencies.append(latency)
                    break
                }
                guard ContinuousClock.now < deadline else { throw Failure("Seed stage timeout") }
                try await Task.sleep(for: .microseconds(100))
            }
        }
        print("cancel_stage=Seed search observed=\(latencies.count)")
        fflush(nil)
        return latencies
    }

    @MainActor static func terminal(_ state: GenerationController) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(120))
        while state.isWorking {
            guard ContinuousClock.now < deadline else { throw Failure("Worker timeout") }
            try await Task.sleep(for: .milliseconds(1))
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
                append(segment.x1.bitPattern); append(segment.y1.bitPattern)
                append(segment.x2.bitPattern); append(segment.y2.bitPattern)
                append(UInt32(index)); append(UInt32(offset))
            }
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }

    struct Failure: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }
}

@MainActor private final class Footprint {
    private(set) var peak: UInt64 = 0
    var current: UInt64 {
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
    func record() { peak = max(peak, current) }
    func reset() { peak = current }
}

// Only used for targeted measurements. Normal generation supplies no observer.
private final class CheckpointObservation: @unchecked Sendable {
    private let lock = NSLock()
    private var current: UInt32 = 0
    var stage: UInt32 { lock.withLock { current } }
    func update(_ stage: UInt32) { lock.withLock { current = stage } }
}
