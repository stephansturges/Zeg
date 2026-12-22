# Threat model

Zeg performs dictation and cleanup offline. Building and distributing the
app involve separate network and trust requirements. The release controls
below apply to future signed distributions. The initial public commit
provides source for local builds.

## Security and privacy goals

Zeg aims to:

1. keep microphone samples and transcripts on the user's Mac;
2. avoid durable Zeg audio and transcript history;
3. make runtime networking and silent updates absent and auditable;
4. insert text with the narrowest practical macOS mechanisms;
5. make release source, dependency, and model inputs immutable and verifiable;
6. prevent an altered or unnotarized artifact from being presented as an
   official release; and
7. avoid logging content that could reconstruct a user's dictation.

## Data flow and trust boundaries

```text
                    connected release boundary
 Git source ─┐
 FluidAudio subset ┼─ provenance checks ─ build ─ sign ─ Apple notarize ─ DMG
 HF models ──┤
 llama.cpp source + reviewed metallib ─┘
                                      │
──────────────────────── installed runtime boundary ────────────────────────
                                      ▼
 microphone → process memory → Core ML/ANE → final text ─┬─→ focused app
                                                         │
                      S1-mini by Superwhisper ← text only┘
                         sealed llama.cpp/Metal      └─ optional clipboard
```

Trusted components are the selected source revision, reviewed vendored
FluidAudio subset, checksum-locked model revisions, the local build environment,
Apple's code-signing/notarization system, macOS frameworks, and the local user
account. The focused application is a recipient, not part of Zeg's
privacy boundary.

## Threats and mitigations

| Threat | Mitigation | Residual risk |
| --- | --- | --- |
| Audio or transcripts are sent to a service | No runtime networking implementation; no network entitlement, updater, telemetry, or remote model API; the vendored ASR subset omits FluidAudio downloader/cache clients; source scans and the final binary gate reject networking APIs and linked CFNetwork/Network frameworks. | The app is deliberately not sandboxed because cross-app text insertion requires Accessibility. A malicious future change could restore networking unless review and local checks catch it. Host firewall monitoring provides additional assurance. |
| Sensitive content is left on disk | Audio, in-progress speech tokens, section fingerprints and transcripts are memory-only. Pending retries expire when the bubble closes or after two minutes, whichever comes first. | macOS may page process memory, capture diagnostics, or expose data to a privileged process. The destination app may persist inserted text. |
| Logs leak content | Logger accepts only a closed enum of event identifiers plus error type names. | OS-level crash reports or diagnostics outside Zeg's implementation are governed by macOS settings. |
| Live preview exposes or persists dictated text | Text display is opt-in and off by default. Only the separately selected final result can be inserted or copied. After a configurable countdown the panel fades over three seconds. Hovering keeps the result available. Closing the panel clears recovery. | Nearby people and display-capture or screen-sharing software can observe visible preview text. Repeated local inference uses additional compute and can delay final transcription on slower Macs. |
| Global activation becomes an input logger | Fn uses modifier-change events and an aggregate key-down count to exclude chords. The app receives no global keystroke stream. Carbon receives other configured shortcuts. Optional pointer activation filters middle and extra buttons to the selected number. | Accessibility grants broad powers. Signature and source verification matter. |
| Standalone Fn conflicts with emoji | With Fn selected, Zeg checks the linked HIToolbox framework for the two undocumented Globe action functions. It temporarily replaces only the emoji setting and stores a local restoration flag. It leaves input switching and Apple Dictation alone. | A macOS change can disable this preset. New installations can fall back to Option–Space. After an interrupted exit, reopen Zeg or choose the desired Globe action in System Settings → Keyboard. |
| Dictation reaches a different field | Zeg checks the foreground app against the one captured at the start. In supported Chromium browsers it checks the original window and editor, rejects secure fields and sends a single targeted edit. It never retries an uncertain edit automatically. | A page can change focus between validation and delivery, suppress input or modify text after insertion. A caret or character count change cannot prove what the page saved. Check the field before pasting again. |
| Continuing repeats or overwrites an earlier edit | Only an explicit Continue carries the current note forward. On a delivered result, the earlier wording must be an unchanged prefix. Zeg checks the focused app, window, field and collapsed cursor, plus the character count where available, before sending just the suffix. A revised prefix, uncertain insertion or failed append leaves the full note available through Copy. | macOS does not provide an atomic compare-and-append across apps. An edit that leaves the same length and cursor position can escape detection. Check the destination, especially in terminals. |
| Clipboard leaks transcript | Automatic fallback is off by default. Stopping Smart Mode uses one clipboard write for multiline text in a terminal or supported browser even with fallback off. Both paths restore the prior clipboard if unchanged. Explicit Copy intentionally replaces the clipboard until the next clipboard change. | Clipboard managers, Universal Clipboard, or other same-user processes can observe temporary and explicitly copied values. |
| Model changes after review | Exact Hugging Face commit plus per-file sizes and SHA-256 values; fetch occurs only during build; verifier rejects missing and extra files. Model bytes are inside the signed app. | Model behavior itself is not formally verified and can make inaccurate or biased transcriptions. |
| Cleanup exfiltrates a transcript or loads replacement code | Only the final transcript reaches S1-mini by Superwhisper. Quick cleanup uses it for English. Smart Mode uses the same local helper with an adapter for multilingual rewriting. Its GGUF and the sealed precompiled Metal library load from fixed signed-bundle-relative paths with exact size/hash manifests. The linked llama.cpp subset has no downloader, server, socket, dynamic-backend discovery, environment steering, or runtime shader compiler. Product evaluation runs with networking denied and hostile `GGML_*` values. | macOS frameworks and privileged local software remain outside this guarantee; a malicious future source change must be caught by review, static gates, or runtime observation. |
| Cleanup hallucinates, loses, or misroutes text | One typed session owns final ASR, immutable directive parsing, cleanup, recovery, and exactly-once insertion. Quick failures use the original transcript. When a legacy command was recognized, the fallback is the command-stripped raw transcript. Failed Smart rewrites leave the original available to copy. A previous cleanup cannot mutate a newer session. | A structurally valid rewrite can still alter meaning. Users must review consequential text. |
| A list or email mention unexpectedly becomes a command | Ordinary dictation treats both words literally. Builds without the adapter retain the optional command detector for English. | Check Smart rewrites after insertion. Warnings do not prevent insertion. |
| A terminal executes a pasted line | Ordinary prose is joined into one line. Stopping Smart Mode inserts multiline output automatically. Setup and Settings warn about terminal execution. Zeg rechecks the recording window and field and trims trailing line breaks. | A terminal can run earlier lines. Use ordinary dictation or a text editor to inspect text before sending it to a shell. |
| Cleanup exhaustion blocks microphone release or the next shortcut | The app releases the microphone before waiting for preview cancellation or cleanup. Cleanup has a bounded deadline, runs outside the capture critical path, and a new press expedites a new session without awaiting old work. | Severe system-wide scheduler or memory pressure can still delay the process; lifecycle diagnostics identify the stage without logging content. |
| Dependency substitution | The reviewed FluidAudio subset and provenance are committed with the app; its origin is pinned by full Git commit; GitHub Actions are pinned by full commit; release SBOM and source archive record the inputs. | A compiler/platform or repository compromise remains possible. Source review and signed provenance reduce, but do not eliminate, this class. |
| Release artifact is replaced | Developer ID signature, Apple notarization ticket, published SHA-256, and GitHub provenance/SBOM attestations; verification instructions are public. | The Apple developer account, repository release permissions, or signing secrets could be compromised. Branch/environment protection and key rotation are operator responsibilities. |
| Silent update introduces new behavior | There is no updater or appcast. Users install updates manually. | Users must actively check for and install security updates. |

## Explicit non-goals

Zeg does not attempt to protect dictation from:

- a compromised macOS installation, kernel, firmware, microphone driver, or
  administrator/root account;
- malware running as the user that can inspect memory, Accessibility events, or
  the pasteboard;
- the application receiving inserted text, including its sync and telemetry;
- someone who can hear the speaker or access the physical microphone;
- model errors, hallucinations, bias, or unsuitable use in safety-critical
  contexts; or
- the network activity needed on a separate build/release machine.

## Release gates

A release fails if any of these conditions is not met:

- all tests and static offline-contract scans pass;
- all three model trees and the sealed Metal library match their committed manifests exactly;
- the app contains the expected bundle ID, minimum OS, exact legal files, models, and S1-mini/Qwen/llama.cpp attribution;
- the app has no network, iCloud, associated-domain, app-group, or debug
  entitlement; the signed entitlement dictionary must exactly equal
  `Documentation/Distribution/Zeg.entitlements` (microphone input only);
- direct dynamic-library dependencies must remain within the reviewed set:
  Accelerate, Foundation, Metal, MetalKit, AVFAudio, AVFoundation, AppKit,
  ApplicationServices, AudioToolbox, Carbon, CoreAudio, CoreFoundation,
  CoreGraphics, CoreML, CryptoKit (in-memory audio window fingerprints),
  NaturalLanguage (local language detection and sentence boundaries),
  QuartzCore (transcript layers and animations), ServiceManagement, SwiftUI,
  the system Swift runtime, libSystem, libc++, and libobjc. Any newly linked framework fails closed until
  this allowlist is deliberately reviewed and updated;
- the app and DMG have the expected Developer ID team, valid signatures,
  accepted notarization, and stapled tickets;
- checksums, SPDX SBOM, provenance metadata, complete corresponding source, and
  GitHub provenance and SBOM attestations accompany the DMG; and
- the release tag resolves to the exact source revision being built.

See [VERIFY_RELEASE.md](VERIFY_RELEASE.md) for independent verification and
[SECURITY.md](../SECURITY.md) for private reporting.
