# Verifying Zeg 0.1.4

[Download build 26 and its checksums](https://github.com/stephansturges/Zeg/releases/tag/v0.1.4).
Both the disk image and the app have Developer ID Application signatures
for Stephan Sturges (team `5DDG26VB24`) and stapled Apple notarization tickets.

Assuming you downloaded the disk image to Downloads, run

```sh
DMG="$HOME/Downloads/Zeg-0.1.4-arm64.dmg"
shasum -a 256 "$DMG"
```

The expected SHA-256 is

```text
a7b921d90385e95a120f358434f3362474a28d0b3756dd5b7f620cf99b4df752
```

A matching hash confirms that the bytes match this release. Check the
signature and ticket with Apple's tools. Stop if checks disagree or fail.

```sh
codesign --verify --strict --verbose=2 "$DMG"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
xcrun stapler validate "$DMG"
```

## Checking the complete release

Run these commands from the tagged source on a Mac with Xcode installed.
The release verifier mounts the disk image read-only and checks both
signatures, the nested editor, Gatekeeper, stapled tickets, metadata, entitlements, bundled
models, Metal library, legal notices and the executable’s dependencies.

```sh
APPLE_TEAM_ID=5DDG26VB24 ./scripts/verify-release.sh "$DMG"
```

The assets include matching source, an SPDX bill of materials, checksums
and a build record. Check the source revision against the tag. Run
`shasum -a 256 -c SHA256SUMS` in the folder containing all the assets.

## Checking the GitHub attestations

Zeg was built and signed on a Mac. A manual GitHub workflow attests to
the release hashes and the SPDX inventory. It checks the metadata against
the tag without rebuilding the app. Use GitHub CLI to check both signatures.

```sh
verify_zeg() {
  gh attestation verify "$DMG" --repo stephansturges/Zeg \
    --signer-workflow stephansturges/Zeg/.github/workflows/attest.yml \
    --source-ref refs/tags/v0.1.4 --deny-self-hosted-runners "$@"
}
verify_zeg
verify_zeg --predicate-type https://spdx.dev/Document
```

Zeg includes no automatic updater. Quit an older process before replacing
its app. Report unexpected behavior through the [security policy](../SECURITY.md).
