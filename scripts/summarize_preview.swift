import Foundation

struct BenchmarkError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func rows(in url: URL) throws -> [[String?]] {
    let doc = try XMLDocument(contentsOf: url, options: [.nodeLoadExternalEntitiesNever])
    var definitions: [String: String] = [:]
    return try doc.nodes(forXPath: "//node/row").map { row in
        (row.children ?? []).compactMap { $0 as? XMLElement }.map { field in
            if let reference = field.attribute(forName: "ref")?.stringValue {
                return definitions[reference]
            }
            let value = field.stringValue.flatMap { $0.isEmpty ? nil : $0 }
                ?? field.attribute(forName: "fmt")?.stringValue
            if let identifier = field.attribute(forName: "id")?.stringValue {
                definitions[identifier] = value
            }
            return value
        }
    }
}

guard CommandLine.arguments.count == 2 else {
    throw BenchmarkError("Usage: swift scripts/summarize_preview.swift path/to/trace-output")
}
let output = URL(filePath: CommandLine.arguments[1])
let signposts = try rows(in: output.appending(path: "signposts.xml"))
    .filter { $0.count > 11 && $0[6] == "Preview Navigation" && $0[9] == "DrawingBotMac" }
guard signposts.count == 12 else {
    throw BenchmarkError("Expected six complete navigation intervals.")
}
let intervals: [Range<UInt64>] = try (0..<6).map { run in
    let begin = signposts[2 * run]
    let end = signposts[2 * run + 1]
    guard begin[3] == "Begin", end[3] == "End", begin[5] == end[5],
          let first = begin[0].flatMap(UInt64.init), let last = end[0].flatMap(UInt64.init), first < last
    else { throw BenchmarkError("Incomplete navigation interval for run \(run).") }
    return first..<last
}

var displays: [UInt32: Set<UInt64>] = [:]
for frame in try rows(in: output.appending(path: "frames.xml")) {
    guard frame.count >= 6, let display = frame[2].flatMap(UInt32.init), display != .max,
          let seed = frame[5].flatMap(UInt32.init), seed != .max,
          let start = frame[0].flatMap(UInt64.init), let duration = frame[1].flatMap(UInt64.init)
    else { continue }
    // Some Xcode exports encode pre-origin starts as unsigned values. The sum
    // wraps into trace-relative nanoseconds at the end of the frame lifetime.
    let present = start &+ duration
    if intervals.contains(where: { $0.contains(present) }) {
        displays[display, default: []].insert(present)
    }
}

let rankings = displays.sorted { $0.value.count > $1.value.count }
guard let (display, presented) = rankings.first, presented.count > 6,
      rankings.dropFirst().allSatisfy({ $0.value.count * 4 < presented.count })
else { throw BenchmarkError("Could not isolate the app's active display in the frame lifetimes.") }

print("App frame-lifetime display \(display); candidates \(rankings.map { "\($0.key):\($0.value.count)" }.joined(separator: ", "))")
print("Run | Frames | p95 (ms) | Maximum (ms)")
for (run, interval) in intervals.enumerated() {
    let frames = presented.filter { interval.contains($0) }.sorted()
    guard frames.count > 1 else { throw BenchmarkError("Insufficient frame data for run \(run).") }
    let times = [interval.lowerBound] + frames + [interval.upperBound]
    let gaps = zip(times, times.dropFirst()).map { Double($1 - $0) / 1_000_000 }.sorted()
    let p95 = gaps[Int((Double(gaps.count) * 0.95).rounded(.up)) - 1]
    let maximum = gaps[gaps.count - 1]
    print("\(run == 0 ? "Warm-up" : String(run)) | \(frames.count) | \(String(format: "%.2f", p95)) | \(String(format: "%.2f", maximum))")
}
