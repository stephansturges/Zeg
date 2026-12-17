#!/usr/bin/env python3
"""Bind a locally built release to its tag without giving the runner draft write access."""

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify(manifest, tag):
    require(re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag), "Expected a stable version tag")
    stem = "Zeg-" + tag[1:]
    dmg, source = stem + "-arm64.dmg", stem + "-source.tar.gz"
    sbom, record = stem + ".spdx.json", stem + "-provenance.json"
    hashes = manifest["hashes"]
    names = [dmg, source, sbom, record, "SHA256SUMS"]
    require(set(hashes) == set(names), "Unexpected release files")
    require(all(re.fullmatch(r"[a-f0-9]{64}", h) for h in hashes.values()), "Invalid SHA-256")
    require(hashes[dmg] in Path("Documentation/VERIFY_RELEASE.md").read_text().splitlines(),
            "DMG differs from the tagged verification guide")
    checksums = "".join(f"{hashes[name]}  {name}\n" for name in names[:-1])
    for name in (sbom, record, "SHA256SUMS"):
        data = manifest[name].encode()
        require(hashlib.sha256(data).hexdigest() == hashes[name], f"Digest mismatch for {name}")
    require(checksums == manifest["SHA256SUMS"], "Checksum file differs from draft")
    checksums += f"{hashes['SHA256SUMS']}  SHA256SUMS\n"

    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    provenance = json.loads(manifest[record])
    build = provenance["build"]
    require(build["sourceRevision"] == revision and build["sourceTag"] == tag
            and build["version"] == tag[1:] and build["builder"] == "local"
            and build["repository"] == "https://github.com/stephansturges/Zeg"
            and provenance["releaseContract"]["releaseChannel"] == "official",
            "Wrong release, builder or source revision")
    require(provenance["subject"] == [
        {"name": name, "digest": {"sha256": hashes[name]}} for name in (dmg, source, sbom)
    ], "Build record differs from draft")
    inventory = json.loads(manifest[sbom])
    require(inventory["documentNamespace"].endswith(f"/{stem}-{revision}"), "Wrong SPDX revision")
    require([(f["fileName"], f["checksums"]) for f in inventory["files"]] == [
        (name, [{"algorithm": "SHA256", "checksumValue": hashes[name]}]) for name in (dmg, source)
    ], "SPDX inventory differs from draft")
    return dmg, checksums, manifest[sbom], manifest[record]


def prepare(receipt, directory):
    draft = json.loads(receipt.read_bytes())
    require(draft["draft"] and not draft["prerelease"] and len(draft["assets"]) == 5,
            "Expected the five uploaded draft assets")
    manifest = {"hashes": {}}
    for asset in draft["assets"]:
        name = asset["name"]
        require(Path(name).name == name and asset["state"] == "uploaded", "Invalid draft asset")
        file = directory / name
        with file.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        require(asset["digest"] == "sha256:" + digest and file.stat().st_size == asset["size"],
                f"GitHub and local copy disagree for {name}")
        manifest["hashes"][name] = digest
        if name == "SHA256SUMS" or name.endswith(".json"):
            manifest[name] = file.read_bytes().decode()
    verify(manifest, draft["tag_name"])
    encoded = base64.b64encode(json.dumps(manifest).encode()).decode()
    require(len(encoded) < 65000, "Manifest exceeds dispatch input size")
    print(json.dumps({"manifest": encoded}))


def check():
    manifest = json.loads(base64.b64decode(os.environ["RELEASE_MANIFEST"], validate=True))
    dmg, sums, inventory, record = verify(manifest, os.environ["GITHUB_REF_NAME"])
    Path("release-checksums.txt").write_text(sums)
    Path("release.spdx.json").write_text(inventory)
    Path("release-provenance.json").write_text(record)
    subprocess.run(["python3", "scripts/check-attribution.py", "--sbom", "release.spdx.json",
                    "--provenance", "release-provenance.json"], check=True)
    with open(os.environ["GITHUB_OUTPUT"], "a") as out:
        print(f"name={dmg}", file=out)
        print(f"digest=sha256:{manifest['hashes'][dmg]}", file=out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    prep = commands.add_parser("prepare")
    prep.add_argument("receipt", type=Path)
    prep.add_argument("directory", type=Path)
    commands.add_parser("check")
    args = parser.parse_args()
    if args.command == "prepare":
        prepare(args.receipt, args.directory)
    else:
        check()
