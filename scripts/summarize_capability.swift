import Foundation

guard CommandLine.arguments.count == 2 else { fatalError("Usage: summarize_capability.swift signposts.xml") }
let url = URL(filePath: CommandLine.arguments[1])
let document = try XMLDocument(contentsOf: url, options: [.nodeLoadExternalEntitiesNever])
var definitions: [String: String] = [:]
var starts: [String: UInt64] = [:]
var times: [String: [Double]] = [:]
for row in try document.nodes(forXPath: "//node/row") {
    var fields: [String: String] = [:]
    for field in (row.children ?? []).compactMap({ $0 as? XMLElement }) {
        let value: String?
        if let reference = field.attribute(forName: "ref")?.stringValue {
            value = definitions[reference]
        } else {
            value = field.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? field.attribute(forName: "fmt")?.stringValue
            if let id = field.attribute(forName: "id")?.stringValue { definitions[id] = value }
        }
        if let name = field.name { fields[name] = value }
    }
    guard fields["subsystem"] == "DrawingBotMac",
          let name = fields["signpost-name"],
          let id = fields["os-signpost-identifier"],
          let stamp = fields["event-time"].flatMap(UInt64.init),
          let event = fields["event-type"] else { continue }
    let key = name + ":" + id
    if event == "Begin" {
        starts[key] = stamp
    } else if event == "End", let start = starts.removeValue(forKey: key) {
        times[name, default: []].append(Double(stamp - start) / 1e6)
    }
}
for name in ["Complete run", "Engine computation", "Geometry transfer", "Cancel request to terminal", "Seed cancel request to terminal"] {
    let measurements = times[name, default: []]
    let observed = name.contains("cancel request") || name == "Cancel request to terminal" ? measurements : Array(measurements.prefix(6).dropFirst())
    print("\(name): \(observed)")
}
