import hashlib
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys

from app.schemas import EnginePlotResponse
from app.services.workflow import apply_pen_assignment, build_svg_document, build_svg_groups, select_active_pen

if len(sys.argv) != 4:
    raise SystemExit("Usage: export_classic_rust.py V4_CHECKOUT OUTPUT_DIR RUST_PROBE")
reference, output, probe = (Path(arg).resolve() for arg in sys.argv[1:])
output.mkdir(parents=True, exist_ok=True)
harness = runpy.run_path(str(reference / "scripts/compare_v3_v4_pfms.py"))
case = harness["resolve_case"]("sketch-lines", "parity-full")
for name in ("Parrot", "Mountain"):
    source = reference / "TestImages" / (name + ".jpg")
    request = {
        "requestVersion": "1.0", "pfmId": case["v4_id"], "sourceAsset": str(source),
        "drawingArea": case["drawing_area"], "raster": case["raster"],
        "settings": case["effective_settings"],
    }
    request_bytes = json.dumps(request).encode()
    (output / (name + ".request.json")).write_bytes(request_bytes)
    result_path = output / (name + ".engine.json")
    with result_path.open("wb") as stream:
        subprocess.run([probe], input=request_bytes, stdout=stream, check=True)
    result = EnginePlotResponse.model_validate_json(result_path.read_bytes())
    pens = case["drawing_set"]
    apply_pen_assignment(case["v4_id"], result, pens)
    if not result.paths or result.warnings:
        raise SystemExit(f"{name}: unexpected plot result ({result.warnings})")
    groups = build_svg_groups(result, pens, select_active_pen(pens))
    svg = output / (name + ".v4.svg")
    svg.write_text(build_svg_document(result, groups, "Sketch Lines"), encoding="utf8")
    summary = {
        "sourceSHA256": hashlib.sha256(source.read_bytes()).hexdigest(),
        "svgSHA256": hashlib.sha256(svg.read_bytes()).hexdigest(),
        "stats": result.stats.model_dump(by_alias=True), "warnings": result.warnings,
        "bounds": result.bounds.model_dump(by_alias=True),
        "pens": [{key: val for key, val in group.items() if key != "markup"} for group in groups],
        "safetyBudget": os.environ.get("ENGINE_SEGMENT_SAFETY_BUDGET", "500000"),
    }
    (output / (name + ".summary.json")).write_text(json.dumps(summary, indent=2) + "\n")
    print(name, summary["bounds"], [group["segment_count"] for group in groups], result.warnings, flush=True)
