#!/usr/bin/env python3
"""Record release inputs and distinguish local builds from GitHub attestations."""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def created_time() -> str:
    epoch = os.environ.get("SOURCE_DATE_EPOCH")
    instant = datetime.fromtimestamp(int(epoch), timezone.utc) if epoch else datetime.now(timezone.utc)
    return instant.replace(microsecond=0).isoformat().replace("+00:00", "Z")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--source-revision", required=True)
    parser.add_argument("--source-tag", required=True)
    parser.add_argument("--workflow", default="scripts/build-release-local.sh")
    parser.add_argument("--signature", default="Developer ID Application")
    parser.add_argument(
        "--notarization",
        default="Apple notary service with stapled ticket",
    )
    parser.add_argument("--release-channel", default="official")
    parser.add_argument("--artifact", action="append", required=True, type=Path)
    args = parser.parse_args()

    if len(args.source_revision) != 40 or any(c not in "0123456789abcdef" for c in args.source_revision):
        print("error: source revision must be a full lowercase Git object ID", file=sys.stderr)
        return 1

    repo_root = Path(__file__).resolve().parent.parent
    model_manifest_path = repo_root / "Models" / "TranscribePsy2-0.6B.json"
    model_manifest = json.loads(model_manifest_path.read_text(encoding="utf-8"))
    compact_model_manifest_path = (
        repo_root / "Models" / "TranscribePsy2-250M-EU-sub.json"
    )
    compact_model_manifest = json.loads(
        compact_model_manifest_path.read_text(encoding="utf-8")
    )
    smart_path = repo_root / "Models" / "SmartMode.json"
    smart = json.loads(smart_path.read_text(encoding="utf-8"))
    s1_manifest_path = repo_root / "Models" / "s1-mini-gguf.json"
    s1_manifest = json.loads(s1_manifest_path.read_text(encoding="utf-8"))
    metallib_manifest_path = repo_root / "Vendor" / "LlamaLocal" / "METALLIB.json"
    metallib_manifest = json.loads(metallib_manifest_path.read_text(encoding="utf-8"))
    subprocess.run([str(repo_root / "scripts" / "check-attribution.py")], check=True)
    subjects = []
    for artifact in args.artifact:
        if not artifact.is_file():
            print(f"error: release artifact not found: {artifact}", file=sys.stderr)
            return 1
        subjects.append({"name": artifact.name, "digest": {"sha256": sha256(artifact)}})

    repository = os.environ.get("GITHUB_REPOSITORY", "stephansturges/Zeg")
    metadata = {
        "schemaVersion": 1,
        "subject": subjects,
        "build": {
            "repository": f"https://github.com/{repository}",
            "sourceRevision": args.source_revision,
            "sourceTag": args.source_tag,
            "version": args.version,
            "builder": "GitHub Actions" if os.environ.get("GITHUB_ACTIONS") == "true" else "local",
            "workflow": args.workflow,
            "runnerImage": os.environ.get("ImageOS", "local"),
            "xcodeVersion": os.environ.get("XCODE_VERSION", "unreported"),
            "createdAt": created_time(),
        },
        "materials": [
            {
                "name": "Zeg source",
                "uri": f"git+https://github.com/{repository}.git@{args.source_revision}",
                "digest": {"sha1": args.source_revision},
            },
            {
                "name": "FluidAudioLocal",
                "uri": (
                    "git+https://github.com/FluidInference/FluidAudio.git@"
                    "19600a485baa4998812e4654b70d2bab8f2c9949"
                ),
                "digest": {"sha1": "19600a485baa4998812e4654b70d2bab8f2c9949"},
                "localPath": "Vendor/FluidAudioLocal",
                "adaptedSubset": True,
            },
            {
                "name": "TranscribePsy2-0.6B Core ML",
                "uri": (
                    "https://huggingface.co/qvac/"
                    "TranscribePsy2-0.6B/tree/"
                    + model_manifest["revision"]
                ),
                "digest": {"sha256": sha256(model_manifest_path)},
                "manifest": "Models/TranscribePsy2-0.6B.json",
            },
            {
                "name": "TranscribePsy2-250M-EU-sub Core ML",
                "uri": (
                    "https://huggingface.co/qvac/"
                    "TranscribePsy2-250M-EU-sub/tree/"
                    + compact_model_manifest["revision"]
                ),
                "digest": {"sha256": sha256(compact_model_manifest_path)},
                "manifest": "Models/TranscribePsy2-250M-EU-sub.json",
            },
            {
                "name": "S1-mini by Superwhisper GGUF",
                "uri": (
                    "https://huggingface.co/superwhisper/s1-mini-GGUF/tree/"
                    + s1_manifest["revision"]
                ),
                "digest": {"sha256": sha256(s1_manifest_path)},
                "payloadDigest": {
                    "sha256": "3b41ebe2502cbd03e811d5d16b022f5ab551eda58d62597d152f89535003c634"
                },
                "manifest": "Models/s1-mini-gguf.json",
            },
            {
                "name": "Zeg Smart Mode LoRA for S1-mini by Superwhisper",
                "uri": f"https://huggingface.co/{smart['modelId']}/tree/{smart['revision']}",
                "digest": {"sha256": sha256(smart_path)},
                "payloadDigest": {"sha256": smart["files"][0]["sha256"]},
                "manifest": "Models/SmartMode.json",
            },
            {
                "name": "S1-mini by Superwhisper model card",
                "uri": (
                    "https://huggingface.co/superwhisper/s1-mini/tree/"
                    "65f84bcda1d13df582c4a8443c1c5aa53c0c66db"
                ),
                "digest": {
                    "sha256": "b22a4ce83218b21af2e71c7e0d28b686239a0028299cdbc87e4238b2568cfd97"
                },
            },
            {
                "name": "S1-mini by Superwhisper license",
                "uri": "LICENSES/S1-mini-LICENSE.txt",
                "digest": {
                    "sha256": "d956d2d305a0639211c9cbde71501accb0e1474cc9ddf79a47820a522aff6f98"
                },
                "licenseExpression": "Apache-2.0 AND LicenseRef-S1-mini-Naming-Clause",
            },
            {
                "name": "Qwen3-0.6B base model",
                "uri": (
                    "https://huggingface.co/Qwen/Qwen3-0.6B/tree/"
                    "c1899de289a04d12100db370d81485cdf75e47ca"
                ),
                "digest": {"sha1": "c1899de289a04d12100db370d81485cdf75e47ca"},
                "license": "Apache-2.0",
            },
            {
                "name": "llama.cpp local runtime",
                "uri": (
                    "git+https://github.com/ggml-org/llama.cpp.git@"
                    "9ee9fc04c136ef2ae729bfc60d18961b23c13ddf"
                ),
                "digest": {"sha1": "9ee9fc04c136ef2ae729bfc60d18961b23c13ddf"},
                "localPath": "Vendor/LlamaLocal",
                "manifest": "Vendor/LlamaLocal/FILES.json",
                "adaptedSubset": True,
            },
            {
                "name": "llama.cpp sealed Metal library",
                "uri": "Vendor/LlamaLocal/METALLIB.json",
                "digest": {"sha256": metallib_manifest["artifactSHA256"]},
                "sourceDigest": {"sha256": metallib_manifest["sourceSHA256"]},
                "bytes": metallib_manifest["artifactBytes"],
            },
        ],
        "releaseContract": {
            "runtimeNetwork": "forbidden",
            "modelDelivery": "bundled-and-hash-locked",
            "automaticUpdates": "absent",
            "telemetry": "absent",
            "releaseChannel": args.release_channel,
            "signature": args.signature,
            "notarization": args.notarization,
        },
        "attestation": None,
    }
    if args.release_channel == "official" and os.environ.get("GITHUB_ACTIONS") == "true":
        metadata["attestation"] = {
            "provider": "GitHub actions/attest",
            "modes": ["SLSA build provenance", "SPDX SBOM"],
            "verification": "gh attestation verify <artifact> --repo <owner/repository>",
        }

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(metadata, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    subprocess.run(
        [
            str(repo_root / "scripts" / "check-attribution.py"),
            "--provenance",
            str(args.output),
        ],
        check=True,
    )
    print(f"release metadata written: {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
