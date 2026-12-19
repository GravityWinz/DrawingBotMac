// Add cooperative checkpoints to the local reference crate copied into the build directory.
import Foundation

struct IncompatibleReference: LocalizedError {
    let anchor: String
    var errorDescription: String? { "The reference engine no longer matches the checkpoint anchor: \(anchor)" }
}

func insert(_ insertion: String, before anchor: String, in source: inout String) throws {
    try replace(anchor, with: insertion + anchor, in: &source)
}

func replace(_ anchor: String, with replacement: String, in source: inout String) throws {
    guard let range = source.range(of: anchor),
          source.range(of: anchor, range: range.upperBound..<source.endIndex) == nil
    else { throw IncompatibleReference(anchor: anchor) }
    source.replaceSubrange(range, with: replacement)
}

func instrument(_ source: inout String, from start: String, to end: String,
                _ edit: (inout String) throws -> Void) throws {
    guard let lower = source.range(of: start)?.lowerBound,
          let upper = source.range(of: end, range: lower..<source.endIndex)?.lowerBound
    else { throw IncompatibleReference(anchor: start) }
    let range = lower..<upper
    var section = String(source[range])
    try edit(&section)
    source.replaceSubrange(range, with: section)
}

let file = URL(fileURLWithPath: CommandLine.arguments[1])
var source = try String(contentsOf: file, encoding: .utf8)

try instrument(&source, from: "fn plot_sketch_lines(", to: "fn run_sketch_lines_detail_pass(") { body in
    let signature = "fn plot_sketch_lines(request: &PlotRequest) -> Result<PlotResult, EngineError> {\n"
    try replace(signature, with: """
    type SketchCheckpoint<'a> = dyn FnMut(u32, usize) -> Result<(), EngineError> + 'a;

    \(signature)    plot_sketch_lines_inner(request, segment_safety_budget(), &mut |_, _| Ok(()))
    }

    // Stages 1 through 4 are preparation, seed search, generation, and finalization.
    pub fn plot_sketch_lines_with_checkpoints(
        request: &PlotRequest,
        checkpoint: &mut SketchCheckpoint<'_>,
    ) -> Result<PlotResult, EngineError> {
        plot_sketch_lines_inner(request, Some(500_001), checkpoint)
    }

    fn plot_sketch_lines_inner(
        request: &PlotRequest,
        segment_budget: Option<usize>,
        checkpoint: &mut SketchCheckpoint<'_>,
    ) -> Result<PlotResult, EngineError> {

    """, in: &body)
    try replace("WorkingImage::from_request(request, &mut warnings)?",
                with: "WorkingImage::from_request_with_checkpoints(request, &mut warnings, checkpoint)?", in: &body)
    try replace("    let segment_budget = segment_safety_budget();\n", with: "", in: &body)
    try insert("        checkpoint(2, accepted_segments)?;\n", before: "        let seed_started_at", in: &body)
    try insert("            checkpoint(3, accepted_segments)?;\n", before: "            let candidate_started_at", in: &body)
    try insert("    checkpoint(4, accepted_segments)?;\n", before: "    timing.record_generation", in: &body)
}

try instrument(&source, from: "impl WorkingImage {", to: "        Ok(Self {\n            width,") { body in
    let start = "        let source_path = Path::new(&request.source_asset);"
    try insert("""
            Self::from_request_with_checkpoints(request, warnings, &mut |_, _| Ok(()))
        }

        fn from_request_with_checkpoints(
            request: &PlotRequest,
            warnings: &mut Vec<String>,
            checkpoint: &mut SketchCheckpoint<'_>,
        ) -> Result<Self, EngineError> {
            checkpoint(1, 0)?;

    """, before: start, in: &body)
    try insert("        checkpoint(1, 0)?;\n", before: "        let decoded = apply_crop_settings", in: &body)
    try insert("        checkpoint(1, 0)?;\n", before: "        let grayscale = decoded.to_luma8();", in: &body)
    try insert("        checkpoint(1, 0)?;\n", before: "        compose_source_into_canvas(", in: &body)
    try insert("        checkpoint(1, 0)?;\n", before: "        let width = working.width() as usize;", in: &body)
    try insert("        checkpoint(1, 0)?;\n", before: "        let darkest_area_cache =", in: &body)
}
try source.write(to: file, atomically: true, encoding: .utf8)
