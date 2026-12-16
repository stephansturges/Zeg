# Verifying Zeg

## Development preview 1

[Preview 1](https://github.com/stephansturges/Zeg/releases/tag/v0.1.0-preview.1) contains an ad hoc signed app inside an unsigned disk
image. There is no Apple Developer ID signature, notarization or GitHub
attestation. The checksum lets you compare the bytes with the published
file. It cannot establish the publisher’s identity or guarantee safety.

In Terminal, assuming the DMG is in Downloads, run

```sh
shasum -a 256 ~/Downloads/Zeg-0.1.0-preview.1-arm64.dmg
```

The expected SHA-256 on the release is

```text
82932ff6c55b5518abcc3ad113e8771d3fe413391bb7505dd5258ffc51a11cc3
```

Check against the release’s `SHA256SUMS`. Stop if it differs or if macOS
reports damage or malware. If you trust the source, follow the
[install guide](../README.md#install-zeg) and
[Apple’s guidance](https://support.apple.com/en-us/102445).

The release also includes a source archive, a software bill of materials
and a local build record. Check the source revision against the tag. When
you have all the release files in one directory, you can run
`shasum -a 256 -c SHA256SUMS` there. For local builds follow the
[bundle checks](BUILDING.md#verify-the-bundle).

## Developer ID releases

For a future signed release, start from the
[project’s releases](https://github.com/stephansturges/Zeg/releases).
Check that the tag resolves to the same full commit as the published
provenance and source archive. Verify the SHA-256 checksums in a directory
containing the release assets. Verify GitHub attestations against the
repository and run the release verifier on macOS.

```sh
shasum -a 256 -c SHA256SUMS
gh attestation verify "$DMG" --repo stephansturges/Zeg
./scripts/verify-release.sh "$DMG"
```

Set `DMG` to the downloaded disk image path. If you independently know the
publisher’s Apple team identifier, set `APPLE_TEAM_ID` before verification.
The script checks signatures, Gatekeeper assessment, notarization tickets,
app metadata, entitlements, bundled models, the sealed Metal library and
the executable’s dependency policy. Stop if checks disagree or fail.

Zeg includes no automatic updater. Quit an older process before replacing
its app. Report unexpected behavior through the [security policy](../SECURITY.md).
