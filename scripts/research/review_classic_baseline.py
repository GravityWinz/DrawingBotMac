import hashlib
import json
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFont, ImageOps, ImageStat

if len(sys.argv) != 3:
    raise SystemExit("Usage: review_classic_baseline.py OUTPUT_DIR V4_CHECKOUT")
folder, reference = (Path(arg).resolve() for arg in sys.argv[1:])
renderer = Path(__file__).with_name("render_classic_svg.cjs")
ns = "{http://www.w3.org/2000/svg}"
font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 23)
heading = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Bold.ttf", 30)

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def dimensions(root, unit):
    values = [root.attrib[key] for key in ("width", "height")]
    if not all(value.endswith(unit) for value in values):
        raise ValueError(f"Expected SVG page dimensions in {unit}")
    return [float(value.removesuffix(unit)) for value in values]

def segment_count(root):
    return sum(len(re.findall(r"[Ll]", p.attrib["d"])) for p in root.iter(ns + "path"))

for name in ("Parrot", "Mountain"):
    source = reference / "TestImages" / f"{name}.jpg"
    paths = [folder / version / f"{name}.{version}.svg" for version in ("v3", "v4")]
    roots = [ET.parse(path).getroot() for path in paths]
    v3_without_date, count = re.subn(rb"(?m)^Date: [^\r\n]*", b"Date:", paths[0].read_bytes(), count=1)
    assert count == 1, "Expected the V3 export timestamp in its SVG comment"
    for root in roots:
        assert not list(root.iter(ns + "image")), "Expected vector-only SVG"
    v3_px = dimensions(roots[0], "px")
    v4_mm = dimensions(roots[1], "mm")
    assert all(abs(pixels * 0.35 - mm) < 0.01 for pixels, mm in zip(v3_px, v4_mm))
    legacy_pens = [g.attrib["id"] for g in roots[0].findall(ns + "g")]
    rust_pens = [g.attrib["data-pen-id"] for g in roots[1].iter(ns + "g") if "data-pen-id" in g.attrib]
    assert [name.removeprefix("Copic_Original_").lower().replace("_", "-") for name in legacy_pens] == [
        name.removeprefix("copic-original-") for name in rust_pens
    ] and len(legacy_pens) == 6
    width = int(v3_px[0])
    raster_paths = [folder / f"{name}.{version}.matched.png" for version in ("v3", "v4")]
    for svg, png in zip(paths, raster_paths):
        subprocess.run(["node", renderer, svg, png, str(width)], check=True)
    drawings = [Image.open(image).convert("RGB") for image in raster_paths]
    assert drawings[0].size == drawings[1].size
    difference = ImageChops.difference(*(drawing.convert("L") for drawing in drawings))
    comparison = {
        "sourceSHA256": digest(source), "v3SHA256": digest(paths[0]), "rustSHA256": digest(paths[1]),
        "v3SVGWithExportDateNormalizedSHA256": hashlib.sha256(v3_without_date).hexdigest(),
        "v3PagePixels": v3_px, "rustPageMillimetres": v4_mm, "renderPixels": drawings[0].size,
        "v3SVGLineCommands": segment_count(roots[0]), "rustSVGLineCommands": segment_count(roots[1]),
        "v3SVGPathElements": len(list(roots[0].iter(ns + "path"))),
        "rustSVGPathElements": len(list(roots[1].iter(ns + "path"))),
        "v3Layers": legacy_pens, "rustLayers": rust_pens,
        "v3MeanLuminance": ImageStat.Stat(drawings[0].convert("L")).mean[0],
        "rustMeanLuminance": ImageStat.Stat(drawings[1].convert("L")).mean[0],
        "meanPixelLuminanceDifference": ImageStat.Stat(difference).mean[0],
    }
    (folder / f"{name}.comparison.json").write_text(json.dumps(comparison, indent=2) + "\n")
    display_images = [ImageOps.exif_transpose(Image.open(source)).convert("RGB"), *drawings]
    column = 560
    gap = 24
    display_images = [ImageOps.contain(image, (column, 640)) for image in display_images]
    sheet = Image.new("RGB", (3 * column + 4 * gap, 122 + max(i.height for i in display_images)), "white")
    draw = ImageDraw.Draw(sheet)
    draw.text((gap, 15), name, fill="#18212b", font=heading)
    draw.text((gap, 53), f"Classic Sketch • {v4_mm[0]:g} × {v4_mm[1]:g} mm • six 0.35 mm pens", fill="#465667", font=font)
    for i, (label, image) in enumerate(zip(("Source", "V3 Free", "Current Rust"), display_images)):
        x = gap + i * (column + gap)
        draw.text((x, 87), label, fill="#18212b", font=font)
        sheet.paste(image, (x, 117))
    sheet.save(folder / f"{name}-comparison.png")
    print(f"{name}: {v3_px[0]:g} × {v3_px[1]:g} px; matched comparison written", flush=True)
