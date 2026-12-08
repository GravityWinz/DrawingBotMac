"""Record external engine provenance without modifying the checkout."""
import argparse
import hashlib
import json
import subprocess
from pathlib import Path

project = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--checkout", type=Path, default=project.parent / "DrawingBotV4")
args = parser.parse_args()
checkout = args.checkout.resolve()


def git(*args):
    return subprocess.check_output(["git", "-C", str(checkout), *args], text=True).strip()


crate = Path("crates/drawing-engine")
paths = sorted((checkout / crate / "src").rglob("*.rs"))
paths.append(checkout / crate / "Cargo.toml")
record = {
    "project": "DrawingBotV4",
    "commit": git("rev-parse", "HEAD"),
    "crate": crate.as_posix(),
    "checkout_status": git("status", "--porcelain"),
    "engine_files_sha256": {
        path.relative_to(checkout).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
        for path in sorted(paths)
    },
    "note": "External working-tree snapshot; hashes supplement the commit. Not a dependency lock or a complete reproducibility record.",
}
output = project / "docs" / "engine-reference.json"
output.write_text(json.dumps(record, indent=2) + "\n")
print(f"Recorded engine reference at {output}")
