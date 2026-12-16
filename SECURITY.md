# Security policy

## Reporting scope

Please report issues against the current source on `main`. Include the
commit hash when testing a local build. The first public commit has no
signed binary release.

## Report privately

Use GitHub's **Security → Report a vulnerability** form in the Zeg
repository. If private vulnerability reporting is unavailable, open a public
issue containing only a request for a private contact channel—do not include
technical details there.

Never attach real private audio or transcripts, clipboard contents, account
data from another app, Apple signing material, API keys, certificates, private
keys, passwords, access tokens, or personal information. Use synthetic test
content and redact paths, usernames, bundle data, and system logs.

A useful report includes:

- affected release version and SHA-256;
- macOS and Mac architecture;
- concise impact and expected/observed behavior;
- minimal synthetic reproduction steps;
- whether microphone, Accessibility, clipboard fallback, or launch at login was
  enabled; and
- non-sensitive logs or a small proof of concept, if needed.

Please allow maintainers time to reproduce, prepare a fix, and publish a signed
release before public disclosure. GitHub's private advisory can be used for
coordination and credit. Zeg currently has no paid bug bounty.

## In scope

- unexpected runtime network traffic or data exfiltration;
- audio/transcript persistence or content-bearing logs;
- clipboard restoration/data-loss failures;
- global-hotkey capture beyond the registered shortcut;
- unsafe Accessibility/text insertion behavior;
- model manifest, path traversal, or bundle-integrity bypasses;
- signature, notarization, workflow, secret-handling, dependency, provenance,
  or release-asset substitution weaknesses; and
- permissions or settings behavior that contradicts the privacy statement.

Model transcription mistakes alone are not security vulnerabilities, but a
crafted input that causes memory corruption, code execution, or unintended data
disclosure is in scope.

## Release trust

For future signed builds follow the [verification guide](Documentation/VERIFY_RELEASE.md).
Zeg has no updater. Install updates manually after verifying their origin.
