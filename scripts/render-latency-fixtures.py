#!/usr/bin/env python3
"""Materialize the pinned benchmark phrases for local use only."""

import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


def main():
    root = Path(__file__).resolve().parents[1]
    recipe = root / "Research/latency/fixtures.manifest.json"
    target = root / ".build/latency-audio"
    if target.is_symlink():
        raise SystemExit("Refusing a symlinked audio directory.")
    if target.exists():
        return  # The caller verifies the exact saved set before every run.

    source = recipe.read_bytes()
    manifest = json.loads(source)
    manifest["recipeSHA256"] = hashlib.sha256(source).hexdigest()
    rate = str(manifest["recipe"]["rateWordsPerMinute"])
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        audio = Path(tmp) / "fixtures"
        audio.mkdir()
        for item in manifest["fixtures"]:
            if not re.fullmatch(r"[a-z0-9-]+\.aiff", item["file"]):
                raise SystemExit("Unsafe audio filename in latency recipe.")
            path = audio / item["file"]
            subprocess.run([
                "/usr/bin/say", "-v", item["voice"], "-r", rate,
                "--output-file", str(path), "--file-format=AIFF", item["text"],
            ], check=True)
            info = subprocess.check_output(
                ["/usr/bin/afinfo", str(path)], text=True, env={**os.environ, "LC_ALL": "C"}
            )
            duration = re.search(r"estimated duration:\s+([0-9.]+)", info)
            if not duration:
                raise SystemExit("Cannot read duration of " + item["file"])
            item["durationSeconds"] = float(duration.group(1))
            item["size"] = path.stat().st_size
            item["sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
        (Path(tmp) / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        Path(tmp).rename(target)


if __name__ == "__main__":
    main()
