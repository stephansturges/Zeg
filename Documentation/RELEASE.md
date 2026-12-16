# Distribution

The [first development preview](https://github.com/stephansturges/Zeg/releases/tag/v0.1.0-preview.1) is a local build for Apple silicon.
Its app is ad hoc signed and its DMG is unsigned. It has no Developer ID
signature, Apple notarization or GitHub attestation. [Verification](VERIFY_RELEASE.md)
explains the limits of the checksums. [Building Zeg](BUILDING.md) covers
the toolchain and model preparation.

## Packaging preview 1

From the tagged source with the models and Metal library ready, use a new
output directory. The Finder layout uses the two resolutions of the
installation artwork in `Brand`. The app copy in the disk image omits
machine-specific extended attributes on build inputs.

```sh
out=.build/preview-1
mkdir -p "$out/disk"
./scripts/build-app-bundle.sh --version 0.1.0 --build 9 --output "$out/Zeg.app"
ditto --norsrc "$out/Zeg.app" "$out/disk/Zeg.app"
codesign --verify --deep --strict "$out/disk/Zeg.app"
uvx --from dmgbuild==1.6.7 --with ds-store==1.3.4 --with mac-alias==2.2.4 \
  dmgbuild -s Documentation/Distribution/preview-dmg.py \
  -D app="$PWD/$out/disk/Zeg.app" Zeg "$out/Zeg-0.1.0-preview.1-arm64.dmg"
hdiutil verify "$out/Zeg-0.1.0-preview.1-arm64.dmg"
```

Attach the image read-only and compare the app to the staged bundle.
Verify the Applications link, signature, sealed models, Metal library
and notices. Publish this channel as a prerelease with the exact source
tag, matching archive, SHA-256 list, SPDX file and local build record.
Keep the signing and notarization limitations visible beside the download.

## Preparing a distribution build

From a clean checkout, record the full Git revision and build the app with
an explicit version and build number. Run the local checks, both speech
smoke checks and the CPU and Metal cleanup evaluator. Exercise microphone
selection, keyboard and pointer triggers, cancellation, preview, permission
denial, multiline recovery and clipboard behavior on the intended machines.

`scripts/build-release-local.sh` produces an unsigned development disk
image under `.build/distribution`. It refuses to overwrite an existing
app or image. Keep local test artifacts and credentials out of Git.

A public signed release requires a Developer ID Application identity and
Apple notarization. The repository includes separate scripts for signing,
archiving, notarizing, creating a disk image and verifying it. Sign the app
before archiving it for submission. Staple the approved app, build the DMG,
sign and notarize the DMG, then staple and [verify it](VERIFY_RELEASE.md).
Use a protected signing environment. Never include a private key, certificate
password or Apple account secret in a repository or an issue.

## Corresponding source and provenance

For a release, tag the exact source used to build the artifacts. Include
corresponding source from `scripts/create-source-bundle.sh`, checksums,
the SPDX SBOM from `scripts/generate-sbom.py`, and provenance from
`scripts/generate-provenance.py`. Record the actual builder, toolchain,
signing and notarization status. Verify attribution using
`scripts/check-attribution.py`. Publish signed release assets and their
attestations together. Keep all dependency notices and model licenses in
the bundle.

The manual build workflow performs checks only. It never publishes an
app or creates a GitHub Release.

## Publishing the site

The [product page](https://stephansturges.github.io/Zeg/) is a static
copy of [Site](../Site). Run `python3 -m http.server --bind 127.0.0.1 --directory Site`
from the repository root to preview it. The Fn key plays a scripted
example. The video shows the actual overlay, and the menu and setup
screens use sample settings. The fonts are served locally with their
[Inter Tight](../Site/assets/fonts/Inter-Tight-OFL.txt) and
[IBM Plex Mono](../Site/assets/fonts/IBM-Plex-Mono-OFL.txt) licenses.

Before publishing a new version, update the release links, size, signing
status and checksum in the site and install guide. Verify the download
against the published release. Publish only the contents of `Site`,
including `.nojekyll`, to the root of `gh-pages`. Leave the manual app
build workflow separate.
