# Distribution

Zeg 0.1.0 (build 14) is a local Apple silicon build. The app and disk image
are signed with Developer ID and notarized by Apple. The published hashes
and [verification guide](VERIFY_RELEASE.md) refer to those exact files.
[Building Zeg](BUILDING.md) covers the toolchain and model preparation.

The security policy and threat model bundled with Zeg refer to the
original source-only release. Their signed distribution requirements
apply to this release. Keep those files identical to the ones in the
signed app when preparing the tag.

## Signing the SwiftPM app through Xcode

The build Mac needs Xcode, a signed-in Apple Developer account on the
chosen team, an Apple Development identity in Keychain and permission to use
the team's cloud-managed Developer ID Application certificate. This route
keeps the distribution key with Apple. You can also use a local Developer
ID Application identity with `scripts/sign-release.sh`.

Start from a clean checkout. Use a new directory for each release. Choose
the development signing identity by its hash from
`security find-identity -v -p codesigning`. Set `APPLE_DEVELOPMENT_IDENTITY`
and `APPLE_TEAM_ID` in your local shell. The archive preparation script
only prepares the app. The export step submits it to Apple's notary service.

```sh
out="$PWD/.build/distribution/0.1.0"
mkdir -p "$out/disk"
./scripts/build-app-bundle.sh --version 0.1.0 --build 14 --output "$out/Zeg.app"
archive="$out/Zeg.xcarchive"
./scripts/prepare-developer-id-archive.sh "$out/Zeg.app" "$archive"
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out/upload" \
  -exportOptionsPlist "$archive.export.plist" -allowProvisioningUpdates
```

Wait for Apple to accept the submission. While it's processing, repeat
only the export of the notarized app. Retain the archive for the receipt.

```sh
xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$out/notarized"
ditto "$out/notarized/Zeg.app" "$out/disk/Zeg.app"
xcrun stapler validate "$out/disk/Zeg.app"
spctl --assess --type execute --verbose=2 "$out/disk/Zeg.app"
```

## Building and signing the disk image

The disk image requires its own signature. Set `MACOS_SIGNING_IDENTITY`
to a local Developer ID Application signing identity for the same team.
For notarization, use an existing `notarytool` Keychain profile or create
one interactively with `xcrun notarytool store-credentials`. Set
`NOTARY_KEYCHAIN_PROFILE` to the profile name. The script can alternatively
use an App Store Connect key supplied via `ASC_KEY_ID`, `ASC_PRIVATE_KEY_PATH`
and, for team keys only, `ASC_ISSUER_ID`. Keep credentials outside the repository.

```sh
dmg="$out/Zeg-0.1.0-arm64.dmg"
uvx --from dmgbuild==1.6.7 --with ds-store==1.3.4 --with mac-alias==2.2.4 \
  dmgbuild -s Documentation/Distribution/preview-dmg.py \
  -D app="$out/disk/Zeg.app" Zeg "$dmg"
hdiutil verify "$dmg"
./scripts/sign-release.sh "$dmg"
./scripts/notarize-release.sh "$dmg" "$dmg"
./scripts/verify-release.sh "$dmg"
shasum -a 256 "$dmg"
```

Compute checksums after stapling. Check the Applications link and compare
the mounted app to the notarized export. Preserve the previous release.
Verify each public asset after publishing.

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

### Attesting the draft

The Mac produces all five assets. Use the same version prefix as the DMG
for `-source.tar.gz`, `.spdx.json` and `-provenance.json`. In that order,
include the disk image and source in the SPDX inventory, then both plus
the inventory in the local build record. Set the release channel to
`official`. The build record is created before GitHub signs the release,
so its build-time `attestation` field is null.

Generate `SHA256SUMS` from the asset directory with `shasum -a 256` in
DMG, source, SPDX and provenance order. Upload all five files to a draft
release using the source tag. The tagged verification guide must contain
the stapled DMG's exact hash. With Python 3.11 or later, GitHub CLI,
the draft's numeric ID in `release_id` and its local asset directory
in `assets`, run the following from the tagged checkout.

```sh
repo=stephansturges/Zeg
tag=v0.1.0
gh api "repos/$repo/releases/$release_id" > "$out/draft.json"
python3 scripts/attest-release.py prepare "$out/draft.json" "$assets" > "$out/dispatch.json"
gh workflow run attest.yml --repo "$repo" --ref "$tag" --json < "$out/dispatch.json"
```

The local step compares each file's size and digest to GitHub's draft
receipt. The manual Linux job receives only hashes and public metadata.
It checks the release against the tag and signs the five digests and
the DMG's SPDX inventory. GitHub provenance covers that release step.
It cannot establish how the Mac compiled the executable. The runner has
read-only repository access, no Apple keys and no release publishing
permission. Verify both [attestations](VERIFY_RELEASE.md) against the
local DMG before publishing, then repeat against the public download.
The separate manual build workflow performs checks only.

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
