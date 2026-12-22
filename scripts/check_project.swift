import Foundation

@main
enum ProjectCheck {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fixture = URL(filePath: "docs/fixtures/project-v1.json")
        let drawing = try ProjectStore.open(fixture)
        precondition(drawing.preview.fixture.pens.map(\.id) == ["gray", "black"])
        precondition(drawing.preview.fixture.strokes.map(\.penId) == ["black", "gray"])
        precondition(drawing.preview.fixture.segmentCount == 3)
        precondition(drawing.preview.fixture.strokes[0].segments[0].x2.bitPattern == 23.000000000000004.bitPattern)
        precondition(drawing.project.accepted.input.generator.id == "fixture-lines")
        let saved = folder.appending(path: "saved.drawingbot.json")
        try ProjectStore.save(drawing, to: saved)
        let reopened = try ProjectStore.open(saved)
        precondition(reopened.runId == drawing.runId)
        precondition(reopened.source.original == drawing.source.original)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(drawing.project)
        let after = try encoder.encode(reopened.project)
        precondition(before == after)
        let fixtureSVG = try SVGExport.data(for: drawing.preview.fixture)
        let reopenedSVG = try SVGExport.data(for: reopened.preview.fixture)
        precondition(fixtureSVG == reopenedSVG)
        let svgText = String(decoding: fixtureSVG, as: UTF8.self)
        precondition(svgText.range(of: "data-pen-id=\"gray\"")!.lowerBound < svgText.range(of: "data-pen-id=\"black\"")!.lowerBound)
        precondition(svgText.range(of: "data-stroke-id=\"stroke-2\"")!.lowerBound < svgText.range(of: "data-stroke-id=\"stroke-1\"")!.lowerBound)
        let old = try Data(contentsOf: saved)
        let invalid = folder.appending(path: "invalid.json")
        let badVersion = Data("{\"projectVersion\":2}".utf8)
        try badVersion.write(to: invalid)
        do {
            _ = try ProjectStore.open(invalid)
            preconditionFailure("Unsupported version accepted")
        } catch ProjectError.version {}

        let corrupted = Data(before.dropLast())
        try corrupted.write(to: invalid)
        do {
            _ = try ProjectStore.open(invalid)
            preconditionFailure("Corrupt project accepted")
        } catch ProjectError.invalid {}

        var mutated = try JSONSerialization.jsonObject(with: before) as! [String: Any]
        var accepted = mutated["accepted"] as! [String: Any]
        var input = accepted["input"] as! [String: Any]
        var source = input["source"] as! [String: Any]
        source["widthPx"] = 5
        input["source"] = source
        accepted["input"] = input
        mutated["accepted"] = accepted
        try JSONSerialization.data(withJSONObject: mutated).write(to: invalid)
        do {
            _ = try ProjectStore.open(invalid)
            preconditionFailure("Incorrect source metadata accepted")
        } catch ProjectError.invalidSource {}

        // Replacement of a directory must fail and the temporary file must be removed.
        let directory = folder.appending(path: "existing-directory")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        do {
            try ProjectStore.save(drawing, to: directory)
            preconditionFailure("Directory overwritten")
        } catch ProjectError.writeFailed {}
        let contents = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        precondition(!contents.contains { $0.hasPrefix(".drawingbot-") })
        let unchanged = try Data(contentsOf: saved)
        precondition(old == unchanged)
        try ProjectStore.save(reopened, to: saved)
        print("Project v1 round-trip, exact endpoints, unknown generator, version/source rejection and atomic cleanup checks passed.")

        for path in CommandLine.arguments.dropFirst() {
            let source = try DrawingSource.load(URL(filePath: path))
            let settings = Dictionary(uniqueKeysWithValues: SketchLinesConfiguration.Setting.allCases.map { ($0, String($0.initial)) })
            let configuration = try SketchLinesConfiguration(values: settings, width: "594", height: "420", margin: "10", penWidth: "0.20")
            let generated = try NativeGeneration.run(.init(source: source, configuration: configuration), publish: { _ in })
            let drawing = AcceptedDrawing.generated(generated)
            try ProjectStore.save(drawing, to: saved)
            let restored = try ProjectStore.open(saved)
            precondition(restored.runId == drawing.runId && restored.source.original == source.original)
            let original = drawing.preview.fixture.strokes
            let decoded = restored.preview.fixture.strokes
            precondition(original.count == decoded.count)
            for (lhs, rhs) in zip(original, decoded) {
                precondition(lhs.id == rhs.id && lhs.groupId == rhs.groupId)
                precondition(lhs.segments.count == rhs.segments.count)
                for (a, b) in zip(lhs.segments, rhs.segments) {
                    precondition(a.x1 == b.x1 && a.y1 == b.y1 && a.x2 == b.x2 && a.y2 == b.y2)
                }
            }
            let originalSVG = try SVGExport.data(for: drawing.preview.fixture)
            let restoredSVG = try SVGExport.data(for: restored.preview.fixture)
            precondition(originalSVG == restoredSVG)
            print("\(source.name): \(restored.preview.fixture.segmentCount) exact segments restored with identical SVG")
        }
    }
}
