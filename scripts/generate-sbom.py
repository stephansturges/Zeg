#!/usr/bin/env python3
"""Generate the release SPDX 2.3 JSON bill of materials."""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
from urllib.parse import quote


FLUIDAUDIO_REVISION = "19600a485baa4998812e4654b70d2bab8f2c9949"
MULTILINGUAL_MODEL_REVISION = "262713ce81f8284619a16847a53c98554b07ee4c"
COMPACT_MODEL_REVISION = "c3f5ba66eac916473f9ca74b22cacfc292382200"
S1_MODEL_REVISION = "8eab4779866f477ae6e7f237ca45fc2c65153f50"
S1_MODEL_CARD_REVISION = "65f84bcda1d13df582c4a8443c1c5aa53c0c66db"
QWEN_REVISION = "c1899de289a04d12100db370d81485cdf75e47ca"
LLAMA_REVISION = "9ee9fc04c136ef2ae729bfc60d18961b23c13ddf"
S1_LICENSE_EXPRESSION = "Apache-2.0 AND LicenseRef-S1-mini-Naming-Clause"
S1_ADDITIONAL_TERM = """In addition to the terms of the Apache License, Version 2.0 above: any
   use, distribution, or integration of this model, whether unmodified or
   as part of a derivative work or product, must continue to identify it
   by its original name, "S1-mini" by "Superwhisper", using that exact
   capitalization, regardless of any other name under which the model or
   a product incorporating it is marketed or distributed."""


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
    parser.add_argument("--artifact", action="append", default=[], type=Path)
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    package_source = (repo_root / "Package.swift").read_text(encoding="utf-8")
    vendor_provenance_path = repo_root / "Vendor" / "FluidAudioLocal" / "UPSTREAM.md"
    if "FluidAudioLocal" not in package_source or not vendor_provenance_path.is_file():
        print("error: Package.swift does not use the reviewed FluidAudioLocal target", file=sys.stderr)
        return 1
    vendor_provenance = vendor_provenance_path.read_text(encoding="utf-8")
    if FLUIDAUDIO_REVISION not in vendor_provenance:
        print("error: vendored FluidAudio provenance is not at the approved revision", file=sys.stderr)
        return 1

    manifests = {
        "multilingual": repo_root / "Models" / "TranscribePsy2-0.6B.json",
        "compact": repo_root / "Models" / "TranscribePsy2-250M-EU-sub.json",
        "smart": repo_root / "Models" / "SmartMode.json",
        "s1": repo_root / "Models" / "s1-mini-gguf.json",
    }
    for manifest_path in manifests.values():
        subprocess.run(
            [
                str(repo_root / "scripts" / "verify-model.py"),
                "--manifest",
                str(manifest_path),
                "--manifest-only",
            ],
            check=True,
        )
    multilingual_manifest = json.loads(manifests["multilingual"].read_text(encoding="utf-8"))
    compact_manifest = json.loads(manifests["compact"].read_text(encoding="utf-8"))
    smart_manifest = json.loads(manifests["smart"].read_text(encoding="utf-8"))
    s1_manifest = json.loads(manifests["s1"].read_text(encoding="utf-8"))
    if multilingual_manifest["revision"] != MULTILINGUAL_MODEL_REVISION:
        print("error: multilingual model revision changed unexpectedly", file=sys.stderr)
        return 1
    if compact_manifest["revision"] != COMPACT_MODEL_REVISION:
        print("error: compact model revision changed unexpectedly", file=sys.stderr)
        return 1
    if s1_manifest["revision"] != S1_MODEL_REVISION:
        print("error: S1-mini model revision changed unexpectedly", file=sys.stderr)
        return 1

    subprocess.run([str(repo_root / "scripts" / "check-attribution.py")], check=True)

    repository = os.environ.get("GITHUB_REPOSITORY", "stephansturges/Zeg")
    source_url = f"https://github.com/{repository}"
    namespace_version = quote(args.version, safe="")
    document = {
        "spdxVersion": "SPDX-2.3",
        "dataLicense": "CC0-1.0",
        "SPDXID": "SPDXRef-DOCUMENT",
        "name": f"Zeg-{args.version}",
        "documentNamespace": (
            f"https://github.com/{repository}/spdx/Zeg-"
            f"{namespace_version}-{args.source_revision}"
        ),
        "creationInfo": {
            "created": created_time(),
            "creators": ["Tool: Zeg scripts/generate-sbom.py"],
            "licenseListVersion": "3.26",
        },
        "packages": [
            {
                "name": "Zeg",
                "SPDXID": "SPDXRef-Package-Zeg",
                "versionInfo": args.version,
                "downloadLocation": f"{source_url}/tree/{args.source_revision}",
                "filesAnalyzed": False,
                "licenseConcluded": "GPL-3.0-or-later",
                "licenseDeclared": "GPL-3.0-or-later",
                "copyrightText": "Copyright (c) 2026 Zeg contributors and TypeWhisper contributors",
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": f"pkg:github/{repository}@{args.source_revision}",
                    }
                ],
            },
            {
                "name": "FluidAudioLocal",
                "SPDXID": "SPDXRef-Package-FluidAudio",
                "versionInfo": "0.15.5",
                "downloadLocation": (
                    "git+https://github.com/FluidInference/FluidAudio.git@"
                    + FLUIDAUDIO_REVISION
                ),
                "filesAnalyzed": False,
                "licenseConcluded": "Apache-2.0",
                "licenseDeclared": "Apache-2.0",
                "copyrightText": "NOASSERTION",
                "comment": (
                    "Zeg-vendored, network-free subset adapted from FluidAudio 0.15.5; "
                    "see Vendor/FluidAudioLocal/UPSTREAM.md for changed-file provenance."
                ),
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": (
                            "pkg:github/FluidInference/FluidAudio@"
                            + FLUIDAUDIO_REVISION
                        ),
                    }
                ],
            },
            {
                "name": "TranscribePsy2-0.6B Core ML",
                "SPDXID": "SPDXRef-Package-TranscribePsyModel",
                "versionInfo": MULTILINGUAL_MODEL_REVISION,
                "downloadLocation": (
                    "https://huggingface.co/qvac/"
                    "TranscribePsy2-0.6B/tree/" + MULTILINGUAL_MODEL_REVISION
                ),
                "filesAnalyzed": False,
                "licenseConcluded": "Apache-2.0 AND CC-BY-4.0",
                "licenseDeclared": "Apache-2.0",
                "copyrightText": "NVIDIA Corporation and Tether Data, S.A. de C.V. Core ML conversion by Zeg contributors",
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": (
                            "pkg:huggingface/qvac/"
                            "TranscribePsy2-0.6B@" + MULTILINGUAL_MODEL_REVISION
                        ),
                    }
                ],
            },
            {
                "name": "TranscribePsy2-250M-EU-sub Core ML",
                "SPDXID": "SPDXRef-Package-TranscribePsyCompactModel",
                "versionInfo": COMPACT_MODEL_REVISION,
                "downloadLocation": (
                    "https://huggingface.co/qvac/"
                    "TranscribePsy2-250M-EU-sub/tree/" + COMPACT_MODEL_REVISION
                ),
                "filesAnalyzed": False,
                "licenseConcluded": "Apache-2.0 AND CC-BY-4.0",
                "licenseDeclared": "Apache-2.0",
                "copyrightText": "NVIDIA Corporation and Tether Data, S.A. de C.V. Core ML conversion by Zeg contributors",
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": (
                            "pkg:huggingface/qvac/"
                            "TranscribePsy2-250M-EU-sub@" + COMPACT_MODEL_REVISION
                        ),
                    }
                ],
            },
            {
                "name": "S1-mini by Superwhisper",
                "SPDXID": "SPDXRef-Package-S1Mini",
                "versionInfo": S1_MODEL_REVISION,
                "downloadLocation": (
                    "https://huggingface.co/superwhisper/s1-mini-GGUF/tree/"
                    + S1_MODEL_REVISION
                ),
                "filesAnalyzed": False,
                "licenseConcluded": S1_LICENSE_EXPRESSION,
                "licenseDeclared": S1_LICENSE_EXPRESSION,
                "copyrightText": "NOASSERTION",
                "comment": (
                    "Pinned Q4_K_M GGUF of S1-mini by Superwhisper; model-card revision "
                    + S1_MODEL_CARD_REVISION
                    + "; see Documentation/MODEL_PROVENANCE.md."
                ),
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": (
                            "pkg:huggingface/superwhisper/s1-mini-GGUF@"
                            + S1_MODEL_REVISION
                        ),
                    }
                ],
            },
            {
                "name": "Zeg Smart Mode LoRA for S1-mini by Superwhisper",
                "SPDXID": "SPDXRef-Package-SmartMode",
                "versionInfo": smart_manifest["revision"],
                "downloadLocation": (
                    f"https://huggingface.co/{smart_manifest['modelId']}/tree/{smart_manifest['revision']}"
                ),
                "filesAnalyzed": False,
                "licenseConcluded": S1_LICENSE_EXPRESSION,
                "licenseDeclared": S1_LICENSE_EXPRESSION,
                "copyrightText": "NOASSERTION",
                "checksums": [{"algorithm": "SHA256", "checksumValue": smart_manifest["files"][0]["sha256"]}],
            },
            {
                "name": "Qwen3-0.6B",
                "SPDXID": "SPDXRef-Package-Qwen3",
                "versionInfo": QWEN_REVISION,
                "downloadLocation": (
                    "https://huggingface.co/Qwen/Qwen3-0.6B/tree/" + QWEN_REVISION
                ),
                "filesAnalyzed": False,
                "licenseConcluded": "Apache-2.0",
                "licenseDeclared": "Apache-2.0",
                "copyrightText": "Copyright 2024 Alibaba Cloud",
                "comment": "Base model of S1-mini; base-model weights are not separately packaged.",
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": (
                            "pkg:huggingface/Qwen/Qwen3-0.6B@" + QWEN_REVISION
                        ),
                    }
                ],
            },
            {
                "name": "llama.cpp local runtime",
                "SPDXID": "SPDXRef-Package-LlamaCpp",
                "versionInfo": LLAMA_REVISION,
                "downloadLocation": (
                    "git+https://github.com/ggml-org/llama.cpp.git@" + LLAMA_REVISION
                ),
                "filesAnalyzed": False,
                "licenseConcluded": "MIT",
                "licenseDeclared": "MIT",
                "copyrightText": "Copyright llama.cpp contributors",
                "comment": "Manifest-locked, statically linked, network-free local subset.",
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": "pkg:github/ggml-org/llama.cpp@" + LLAMA_REVISION,
                    }
                ],
            },
        ],
        "hasExtractedLicensingInfos": [
            {
                "licenseId": "LicenseRef-S1-mini-Naming-Clause",
                "name": "S1-mini naming clause",
                "extractedText": S1_ADDITIONAL_TERM,
                "seeAls": [
                    "https://huggingface.co/superwhisper/s1-mini-GGUF/blob/"
                    + S1_MODEL_REVISION
                    + "/LICENSE"
                ],
            }
        ],
        "relationships": [
            {
                "spdxElementId": "SPDXRef-DOCUMENT",
                "relationshipType": "DESCRIBES",
                "relatedSpdxElement": "SPDXRef-Package-Zeg",
            },
            {
                "spdxElementId": "SPDXRef-Package-Zeg",
                "relationshipType": "DEPENDS_ON",
                "relatedSpdxElement": "SPDXRef-Package-FluidAudio",
            },
            {
                "spdxElementId": "SPDXRef-Package-Zeg",
                "relationshipType": "CONTAINS",
                "relatedSpdxElement": "SPDXRef-Package-TranscribePsyModel",
            },
            {
                "spdxElementId": "SPDXRef-Package-Zeg",
                "relationshipType": "CONTAINS",
                "relatedSpdxElement": "SPDXRef-Package-TranscribePsyCompactModel",
            },
            {
                "spdxElementId": "SPDXRef-Package-Zeg",
                "relationshipType": "CONTAINS",
                "relatedSpdxElement": "SPDXRef-Package-S1Mini",
            },
            {
                "spdxElementId": "SPDXRef-Package-Zeg",
                "relationshipType": "CONTAINS",
                "relatedSpdxElement": "SPDXRef-Package-SmartMode",
            },
            {
                "spdxElementId": "SPDXRef-Package-SmartMode",
                "relationshipType": "DEPENDS_ON",
                "relatedSpdxElement": "SPDXRef-Package-S1Mini",
            },
            {
                "spdxElementId": "SPDXRef-Package-S1Mini",
                "relationshipType": "DESCENDANT_OF",
                "relatedSpdxElement": "SPDXRef-Package-Qwen3",
            },
            {
                "spdxElementId": "SPDXRef-Package-Zeg",
                "relationshipType": "DEPENDS_ON",
                "relatedSpdxElement": "SPDXRef-Package-LlamaCpp",
            },
        ],
    }

    files = []
    for index, artifact in enumerate(args.artifact, start=1):
        if not artifact.is_file():
            print(f"error: SBOM artifact not found: {artifact}", file=sys.stderr)
            return 1
        file_id = f"SPDXRef-File-ReleaseArtifact-{index}"
        files.append(
            {
                "fileName": artifact.name,
                "SPDXID": file_id,
                "checksums": [{"algorithm": "SHA256", "checksumValue": sha256(artifact)}],
                "licenseConcluded": "NOASSERTION",
                "copyrightText": "NOASSERTION",
            }
        )
        document["relationships"].append(
            {
                "spdxElementId": "SPDXRef-Package-Zeg",
                "relationshipType": "GENERATES",
                "relatedSpdxElement": file_id,
            }
        )
    if files:
        document["files"] = files

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(document, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    subprocess.run(
        [
            str(repo_root / "scripts" / "check-attribution.py"),
            "--sbom",
            str(args.output),
        ],
        check=True,
    )
    print(f"SPDX SBOM written: {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
