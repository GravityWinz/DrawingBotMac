import Combine
import Foundation

struct GenerationRequest: Sendable {
    let id = UUID()
    let source: DrawingSource
    let configuration: SketchLinesConfiguration
}

struct EngineProvenance: Codable, Sendable {
    let referenceCommit: String
    let dirty: Bool
    let buildInputsSha256: String?
}

struct GeneratedDrawing: Sendable {
    let request: GenerationRequest
    let provenance: EngineProvenance
    let preview: StrokePreview
}

struct GenerationProgress: Equatable, Sendable {
    enum Stage: String, Sendable {
        case preparation = "Preparing source"
        case generation = "Generating strokes"
        case finalization = "Finalizing geometry"
        case transfer = "Reading geometry"
        case preview = "Preparing preview"
    }

    let stage: Stage
    var fraction: Double?
}

enum GenerationUpdate: Sendable {
    case progress(GenerationProgress)
    case preview(StrokePreview)
}

private struct JobEvent: Sendable {
    let id: UUID
    let sequence: UInt64
    let update: GenerationUpdate
}

private final class JobEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var sequence: UInt64 = 0
    let id: UUID
    let stream: AsyncStream<JobEvent>
    private let continuation: AsyncStream<JobEvent>.Continuation

    init(id: UUID) {
        self.id = id
        (stream, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    func publish(_ update: GenerationUpdate) {
        lock.withLock {
            continuation.yield(.init(id: id, sequence: sequence, update: update))
            sequence += 1
        }
    }

    func finish() { continuation.finish() }
}

enum GenerationError: LocalizedError {
    case unavailable, invalidInput, unreadable, resourceLimit, engine, invalidGeometry

    var errorDescription: String? {
        switch self {
        case .unavailable: "Run the app through scripts/run-engine.sh to enable generation."
        case .invalidInput: "The engine rejected the source or Sketch Lines settings."
        case .unreadable: "The engine could not read the prepared image."
        case .resourceLimit: "The source or drawing exceeded the engine limits."
        case .engine: "Sketch Lines did not complete."
        case .invalidGeometry: "Sketch Lines returned invalid geometry."
        }
    }
}

@MainActor
final class GenerationController: ObservableObject {
    enum Phase {
        case idle, running(GenerationProgress), cancelling, cancelled, candidate, accepted, failed(String)
    }

    typealias Worker = @Sendable (GenerationRequest, @escaping @Sendable (GenerationUpdate) -> Void) throws -> GeneratedDrawing

    @Published private(set) var phase = Phase.idle
    @Published private(set) var partial: StrokePreview?
    @Published private(set) var candidate: GeneratedDrawing?
    @Published private(set) var accepted: AcceptedDrawing?

    private let generate: Worker
    private var active: (id: UUID, task: Task<GeneratedDrawing, Error>)?
    private var replacement: GenerationRequest?
    private var invalidated = false
    private var lastSequence: UInt64?

    init(generate: @escaping Worker = NativeGeneration.run) {
        self.generate = generate
    }

    var isWorking: Bool { active != nil }

    func submit(_ request: GenerationRequest) {
        candidate = nil
        if active != nil {
            replacement = request
            invalidate()
        } else {
            start(request)
        }
    }

    func cancel() {
        replacement = nil
        invalidate()
    }

    func accept() {
        guard let candidate else { return }
        accepted = .generated(candidate)
        self.candidate = nil
        phase = .accepted
    }

    func restore(_ drawing: AcceptedDrawing) {
        cancel()
        candidate = nil
        accepted = drawing
        if !isWorking { phase = .accepted }
    }

    func close() {
        cancel()
        candidate = nil
        accepted = nil
    }

    private func invalidate() {
        guard let active else { return }
        invalidated = true
        partial = nil
        phase = .cancelling
        active.task.cancel()
    }

    private func start(_ request: GenerationRequest) {
        let updates = JobEvents(id: request.id)
        let generate = self.generate
        let task = Task.detached(priority: .userInitiated) {
            defer { updates.finish() }
            return try autoreleasepool {
                try generate(request) { update in
                    updates.publish(update)
                }
            }
        }
        invalidated = false
        lastSequence = nil
        active = (request.id, task)
        phase = .running(.init(stage: .preparation))
        Task { [weak self] in
            for await update in updates.stream {
                self?.receive(update)
            }
            let result = await task.result
            self?.finish(result, for: request.id)
        }
    }

    private func receive(_ event: JobEvent) {
        guard active?.id == event.id, !invalidated,
              lastSequence.map({ event.sequence > $0 }) ?? true else { return }
        lastSequence = event.sequence
        switch event.update {
        case .progress(let progress): phase = .running(progress)
        case .preview(let preview): partial = preview
        }
    }

    private func finish(_ result: Result<GeneratedDrawing, Error>, for id: UUID) {
        guard active?.id == id else { return }
        active = nil
        partial = nil
        if let replacement {
            self.replacement = nil
            start(replacement)
        } else if invalidated {
            phase = .cancelled
        } else {
            switch result {
            case .success(let drawing):
                candidate = drawing
                phase = .candidate
            case .failure(let error) where error is CancellationError:
                phase = .cancelled
            case .failure(let error):
                phase = .failed(error.localizedDescription)
            }
        }
    }
}
