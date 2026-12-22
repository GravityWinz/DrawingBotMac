import Foundation

@main
enum SVGCheck {
    static func main() throws {
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(filePath: "docs/fixtures/project-v1.json"))) as! [String: Any]
        let accepted = raw["accepted"] as! [String: Any]
        let input = accepted["input"] as! [String: Any]
        let paperValues = input["paper"] as! [String: Any]
        let paper = PreviewFixture.Paper(width: paperValues["widthMm"] as! Double, height: paperValues["heightMm"] as! Double, units: "mm")
        let pens = (input["pens"] as! [[String: Any]]).map {
            PreviewFixture.Pen(id: $0["id"] as! String, color: $0["color"] as! String, widthMm: $0["widthMm"] as! Double)
        }
        let strokes = (accepted["strokes"] as! [[String: Any]]).map { values in
            let segments = (values["segments"] as! [[Double]]).map {
                PreviewFixture.Segment(x1: $0[0], y1: $0[1], x2: $0[2], y2: $0[3])
            }
            return SVGExport.AssignedStroke(
                penIndex: pens.firstIndex { $0.id == values["penId"] as! String }!,
                stroke: .init(id: values["id"] as! String, groupId: values["groupId"] as? String, segments: segments)
            )
        }
        let count = strokes.reduce(0) { $0 + $1.stroke.segments.count }
        let svg = try SVGExport.data(paper: paper, pens: pens, strokes: strokes, segmentCount: count)
        try verify(svg, paper: paper, pens: pens, strokes: strokes)
        // An invalid count must fail, including when the declared count is larger than the input.
        do {
            _ = try SVGExport.data(paper: paper, pens: pens, strokes: strokes, segmentCount: count + 1)
            fatalError("Invalid segment count accepted")
        } catch SVGExport.ExportError.invalidDrawing {}

        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fixture = PreviewFixture(paper: paper, pen: pens[0], workingImage: .init(
            widthPx: 100, heightPx: 80, sourceWidthPx: 4, sourceHeightPx: 2,
            clipLeftPx: 0, clipTopPx: 0, plottableWidthPx: 100, plottableHeightPx: 80
        ), source: "fixture.png", strokes: [strokes[1].stroke], segmentCount: 1)
        let file = folder.appending(path: "drawing.svg")
        try Data("old".utf8).write(to: file)
        try SVGExport.write(fixture, to: file)
        try verify(Data(contentsOf: file), paper: paper, pens: [pens[0]], strokes: [.init(penIndex: 0, stroke: strokes[1].stroke)])
        do {
            try SVGExport.write(fixture, to: folder.appending(path: "missing/drawing.svg"))
            fatalError("Writing to a missing parent succeeded")
        } catch {}
        let original = try Data(contentsOf: file)
        let invalid = PreviewFixture(paper: paper, pen: pens[0], workingImage: fixture.workingImage, source: fixture.source,
                                     strokes: fixture.strokes, segmentCount: 2)
        do {
            try SVGExport.write(invalid, to: file)
            fatalError("Invalid geometry replaced the file")
        } catch SVGExport.ExportError.invalidDrawing {}
        let after = try Data(contentsOf: file)
        precondition(after == original)
        print("SVG XML, physical units, exact endpoints, pen order and write checks passed.")

        for path in CommandLine.arguments.dropFirst() {
            let fixture = try PreviewFixture.load(geometryURL: URL(filePath: path))
            let svg = try SVGExport.data(for: fixture)
            try verify(svg, paper: fixture.paper, pens: [fixture.pen],
                       strokes: fixture.strokes.map { .init(penIndex: 0, stroke: $0) })
            print("\(fixture.source): \(fixture.strokes.count) paths, \(fixture.segmentCount) exact segments, \(svg.count) SVG bytes")
        }
    }

    static func verify(_ data: Data, paper: PreviewFixture.Paper, pens: [PreviewFixture.Pen],
                       strokes: [SVGExport.AssignedStroke]) throws {
        let parser = XMLParser(data: data)
        let verifier = Verifier(paper: paper, pens: pens, strokes: strokes)
        parser.delegate = verifier
        precondition(parser.parse(), parser.parserError?.localizedDescription ?? "Invalid XML")
        precondition(verifier.penIndex == pens.count && verifier.pathIndex == verifier.expected.count)
    }
}

private final class Verifier: NSObject, XMLParserDelegate {
    let paper: PreviewFixture.Paper
    let pens: [PreviewFixture.Pen]
    let expected: [SVGExport.AssignedStroke]
    var penIndex = 0
    var pathIndex = 0

    init(paper: PreviewFixture.Paper, pens: [PreviewFixture.Pen], strokes: [SVGExport.AssignedStroke]) {
        self.paper = paper
        self.pens = pens
        self.expected = pens.indices.flatMap { index in strokes.filter { $0.penIndex == index } }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        switch elementName {
        case "svg":
            precondition(attributes["xmlns"] == "http://www.w3.org/2000/svg")
            for (key, expected) in [("width", paper.width), ("height", paper.height)] {
                let value = attributes[key]!
                precondition(value.hasSuffix("mm") && Double(value.dropLast(2)) == expected)
            }
            precondition(attributes["viewBox"]!.split(separator: " ").compactMap { Double($0) } == [0, 0, paper.width, paper.height])
        case "g":
            let pen = pens[penIndex]
            precondition(attributes["data-pen-id"] == pen.id && attributes["stroke"] == pen.color)
            precondition(Double(attributes["stroke-width"]!) == pen.widthMm)
            precondition(attributes["fill"] == "none" && attributes["stroke-linecap"] == "round" && attributes["stroke-linejoin"] == "round")
            penIndex += 1
        case "path":
            let assigned = expected[pathIndex]
            let stroke = assigned.stroke
            precondition(assigned.penIndex == penIndex - 1)
            precondition(attributes["data-stroke-id"] == stroke.id && attributes["data-group-id"] == stroke.groupId)
            let tokens = attributes["d"]!.split(separator: " ")
            var offset = 0
            var x: Double?
            var y: Double?
            for segment in stroke.segments {
                if x != segment.x1 || y != segment.y1 {
                    precondition(tokens[offset] == "M")
                    precondition(Double(tokens[offset + 1]) == segment.x1 && Double(tokens[offset + 2]) == segment.y1)
                    offset += 3
                }
                precondition(tokens[offset] == "L")
                precondition(Double(tokens[offset + 1]) == segment.x2 && Double(tokens[offset + 2]) == segment.y2)
                offset += 3
                x = segment.x2
                y = segment.y2
            }
            precondition(offset == tokens.count)
            pathIndex += 1
        default: preconditionFailure("Unexpected SVG element")
        }
        precondition(attributes["transform"] == nil)
    }
}
