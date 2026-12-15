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
guard (2...12).contains(signposts.count), signposts.count.isMultiple(of: 2) else {
    throw BenchmarkError("Expected complete pairs of navigation signposts.")
}
let intervals: [Range<UInt64>] = try (0..<(signposts.count / 2)).map { run in
    let begin = signposts[2 * run]
    let end = signposts[2 * run + 1]
    guard begin[3] == "Begin", end[3] == "End", begin[5] == end[5],
          let first = begin[0].flatMap(UInt64.init), let last = end[0].flatMap(UInt64.init), first < last
    else { throw BenchmarkError("Incomplete navigation interval for run \(run).") }
    return first..<last
}

var swaps: [UInt32: Set<UInt64>] = [:]
var swapDisplayNames: Set<String> = []
for row in try rows(in: output.appending(path: "swaps.xml")) {
    if row.count >= 6, let id = row[5].flatMap(UInt32.init), let timestamp = row[0].flatMap(UInt64.init) {
        swaps[id, default: []].insert(timestamp)
        if let name = row[2] { swapDisplayNames.insert(name) }
    }
}

var displays: [UInt32: Set<UInt64>] = [:]
var lifetimeCounts: [UInt32: Int] = [:]
for frame in try rows(in: output.appending(path: "frames.xml")) {
    guard frame.count >= 6, let display = frame[2].flatMap(UInt32.init), display != .max,
          let seed = frame[5].flatMap(UInt32.init), seed != .max, let swapID = frame[4].flatMap(UInt32.init),
          let start = frame[0].flatMap(UInt64.init), let duration = frame[1].flatMap(UInt64.init)
    else { continue }
    // Some Xcode exports encode pre-origin starts as unsigned values. The sum
    // wraps into trace-relative nanoseconds at the end of the frame lifetime.
    let present = start &+ duration
    guard intervals.contains(where: { $0.contains(present) }) else { continue }
    lifetimeCounts[display, default: 0] += 1
    if let times = swaps[swapID] {
        for time in times {
            let distance = max(time, present) - min(time, present)
            if distance <= 1_000 && intervals.contains(where: { $0.contains(time) }) {
                displays[display, default: []].insert(time)
            }
        }
    }
}

let rankings = displays.sorted { $0.value.count > $1.value.count }
guard let (display, presented) = rankings.first, presented.count > 6,
      rankings.dropFirst().allSatisfy({ $0.value.count * 4 < presented.count })
else { throw BenchmarkError("Could not isolate the app's active display in the frame lifetimes.") }
guard presented.count >= (lifetimeCounts[display, default: 0] * 99) / 100 else {
    throw BenchmarkError("Fewer than 99% of the selected frame lifetimes matched a display swap.")
}

print("App frame-lifetime display \(display); candidates \(rankings.map { "\($0.key):\($0.value.count)" }.joined(separator: ", "))")
let footprintLog = try String(contentsOf: output.appending(path: "footprint.log"), encoding: .utf8)
if let displayLine = footprintLog.split(separator: "\n").first(where: { $0.hasPrefix("display=") }) {
    print("Benchmark window \(displayLine)")
}
print("Display Swap labels \(swapDisplayNames.sorted().joined(separator: ", "))")
print("Verify the swap labels correspond to the benchmark window before comparing these intervals with the target.")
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
