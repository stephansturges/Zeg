# Upstream provenance

The source tree that became Zeg began as a fork of
[TypeWhisper for macOS v1.5.1](https://github.com/TypeWhisper/typewhisper-mac/tree/ea2843f2d179b0f43941e0fb2d3ed92d363eb31e).
The first fork commit, `6b24b2d` in the earlier repository, has parent
`ea2843f2d179b0f43941e0fb2d3ed92d363eb31e`. Zeg does not load TypeWhisper
or require it to be installed. The current app runs TranscribePsy2 through
a local adaptation of FluidAudio and uses llama.cpp for optional S1-mini cleanup.

TypeWhisper and its contributors retain copyright in their work. The upstream
[licensing record](https://github.com/TypeWhisper/typewhisper-mac/blob/ea2843f2d179b0f43941e0fb2d3ed92d363eb31e/LICENSE-COMMERCIAL.md)
at that commit (Git blob `c4bb673add93c1fe1901126c58d6ae1dcd3eaacb`) states

> Open-source usage is licensed under the GNU General Public License v3.0 or
> later (GPL-3.0-or-later).

The upstream [GPL text](https://github.com/TypeWhisper/typewhisper-mac/blob/ea2843f2d179b0f43941e0fb2d3ed92d363eb31e/LICENSE)
has Git blob ID `338d03c2b4276423d8c153ae8478438d1a516d89`. The combined
program is distributed under [GPL-3.0-or-later](LICENSE). TypeWhisper is a
trademark of its respective owner. Zeg uses a separate product name,
interface, artwork and settings domain. It is independent of TypeWhisper.

## Changes in the 16 December 2026 source snapshot

- Removed accounts, cloud engines, plug-ins, telemetry and automatic updates.
- Built a macOS menu bar dictation flow with press-to-toggle and hold controls,
  microphone fallback, a cancellable live preview and short-lived Copy.
- Added two bundled TranscribePsy2 speech models and optional on-device English
  transcript cleanup. Audio and selected text are held only in memory.
- Added safeguards for multiline text, uncertain insertion and clipboard
  changes. Added local build and verification tools.

The initial Zeg commit is a source snapshot. The upstream repository retains
its original authorship and history. The source here includes the modified
runtime subsets, build scripts and manifests. See the [FluidAudio record](Vendor/FluidAudioLocal/UPSTREAM.md),
[llama.cpp record](Vendor/LlamaLocal/UPSTREAM.md), [model provenance](Documentation/MODEL_PROVENANCE.md)
and [third-party notices](THIRD_PARTY_NOTICES.md).
