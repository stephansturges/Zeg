# Distribution

Zeg 0.1.6 (build 28) is a local Apple silicon build. The app and disk image
are signed with Developer ID and notarized by Apple. The published hashes
and [verification guide](VERIFY_RELEASE.md) refer to those exact files.
[Building Zeg](BUILDING.md) covers the toolchain and model preparation.

## Signing build 28 locally

Build 28 uses a local Developer ID Application identity for both the app
and the disk image. Finish [the model and Metal build](BUILDING.md) first.
Use a Mac with a local Developer ID Application private key and a Keychain
profile for `notarytool`. Set `MACOS_SIGNING_IDENTITY` to the signing
identity's hash, `APPLE_TEAM_ID` to the corresponding team ID and
`NOTARY_KEYCHAIN_PROFILE` to the profile name. The signing script signs
the nested editor before the main app. Run from a clean checkout.

```sh
out="$PWD/.build/distribution/0.1.6"
mkdir -p "$out/disk"
./scripts/build-app-bundle.sh --version 0.1.6 --build 28 --output "$out/disk/Zeg.app"
./scripts/sign-release.sh "$out/disk/Zeg.app"
ditto -c -k --keepParent --sequesterRsrc "$out/disk/Zeg.app" "$out/Zeg.zip"
./scripts/notarize-release.sh "$out/Zeg.zip" "$out/disk/Zeg.app"
spctl --assess --type execute --verbose=2 "$out/disk/Zeg.app"
```

Keep the approved app intact. Use it as the input to the disk image step.

## Building and signing the disk image

The disk image requires its own signature. Set `MACOS_SIGNING_IDENTITY`
to a local Developer ID Application signing identity for the same team.
For notarization, use an existing `notarytool` Keychain profile or create
one interactively with `xcrun notarytool store-credentials`. Set
`NOTARY_KEYCHAIN_PROFILE` to the profile name. The script can alternatively
use an App Store Connect key supplied via `ASC_KEY_ID`, `ASC_PRIVATE_KEY_PATH`
and, for team keys only, `ASC_ISSUER_ID`. Keep credentials outside the repository.

```sh
dmg="$out/Zeg-0.1.6-arm64.dmg"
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
tag=v0.1.6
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
from the repository root to preview it. Tapping the orange Fn key cycles through
16 scripted messages in nine languages. The Quick and Smart comparison uses captured outputs from the
release editor on synthetic transcripts. The video shows the earlier three-line overlay. The Continue guide shows the build 26 result panel. The two-part example replays a build 27 edit of synthetic speech. The menu and setup screens use sample settings. The fonts are served locally with their
[Inter Tight](../Site/assets/fonts/Inter-Tight-OFL.txt) and
[IBM Plex Mono](../Site/assets/fonts/IBM-Plex-Mono-OFL.txt) licenses.

The [scored examples](../Site/assets/edits.json) come from [Smart Mode Eval](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/0fc3fb12b9efc301b6168337d28048c7710e9db7/metrics/examples.json). The [build 27 replays](../Site/assets/replays.json) use the same case IDs and come from [the new evaluation](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/metrics/replays.json).
Match each illustration and caption to its case. Compare 0.1.2 with both
0.1.3 and 0.1.5, including warnings and misses. The long example offers a shorter excerpt and the full text. Preserve the [dataset credit](SMART_MODE.md#check-the-receipts). Refresh the content hashes on asset URLs in `index.html` when changing the files.

The [progress graph](../Site/edits.js) loads [the scorecard](../Site/assets/scores.json).
The first four checkpoints use the archived predictions. The fifth uses the
same E drafts with [build 26’s revised checks](../Research/SmartMode/README.md#what-changed-in-014).
Build 27 reruns the editor. Build 28 keeps it unchanged. Keep the two
branches from D distinct. Update the [live words measurements](PERFORMANCE.md#live-words)
separately from controller timings. Each preview bar uses an 80 ms scale.
Keep the startup figures separate from processing a warm request.
For comparisons that began with 0.1.4 show only the two measured points.
The [shop window](../Site/assets/window.json) uses every row for
`turn-en-02` in the rotation set, including misses and warnings.
Check both scoring options and switch examples in WebKit. It can reuse
stale SVG artwork on a fragment change.

Before publishing a new version, update the release links, size, signing
status and checksum in the site and install guide. Verify the download
against the published release. Publish only the contents of `Site`,
including `.nojekyll`, to the root of `gh-pages`. Leave the manual app
build workflow separate.
